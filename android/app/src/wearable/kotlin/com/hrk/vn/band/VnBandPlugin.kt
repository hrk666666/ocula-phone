package com.hrk.vn.band

import android.content.Context
import android.os.Handler
import android.os.Looper
import com.xiaomi.xms.wearable.Wearable
import com.xiaomi.xms.wearable.auth.Permission
import com.xiaomi.xms.wearable.message.OnMessageReceivedListener
import com.xiaomi.xms.wearable.node.Node
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject
import java.util.concurrent.atomic.AtomicBoolean

/**
 * 手环传输桥（小米穿戴 SDK / xms-wearable）。
 *
 * 通道：
 * - `hrk/vn-band`：connect / send / disconnect / probe / appInstalled
 * - `hrk/vn-band/events`：手环端下发的 JSON 消息（单条 String）
 *
 * 协议本身（`__hs__` 握手、`file` 命令集含 `file_chunk` 8KB 分片）在 Dart 侧
 * `lib/core/band/game_transfer.dart` 实现；这里只做 Binder 转发，避免两份状态机。
 * 协议语义对齐手环端 `vn-engine/src/utils/gamefile.js` 与电子书
 * `yeyu-reader/band_protocol/kotlin/BandBookPlugin.kt`。
 *
 * 链路控制帧：EventChannel 上 `tag = "__link__"` 的保留帧不是业务消息，
 * 而是平台侧对链路状态的判断（发送失败、节点掉线等），Dart 侧据此触发重连。
 *
 * 约束（SDK 硬性要求）：手环快应用的包名与签名必须与本 App 完全一致，
 * 否则 `launchWearApp` 会抛 AppNotInstalledException / 签名校验失败。
 * 手环端 rpk 由 `vn-engine/tools/build-device.js --release` 用同一 keystore
 * 导出的 `/sign/release/{private,certificate}.pem` 签名。
 *
 * 编译条件：本文件位于 `src/wearable/kotlin`，仅当
 * `android/app/libs/xms-wearable-lib_1.4_release.aar` 存在时才被加入源集
 * （见 `app/build.gradle.kts`）。未集成 SDK 时 APK 仍可构建，只是不含传输能力。
 */
class VnBandPlugin :
    FlutterPlugin,
    MethodChannel.MethodCallHandler,
    EventChannel.StreamHandler {
    companion object {
        /** 不支持该传输协议的机型（沿用电子书手机端 unsupportedDevices 名单）。 */
        private val UNSUPPORTED_DEVICES = listOf("小米手环8")

        /** 手环端接收页路由（vn-engine manifest router 已注册 pages/push）。 */
        private const val BAND_PUSH_PAGE = "/pages/push"
    }

    private lateinit var context: Context
    private var methods: MethodChannel? = null
    private var events: EventChannel? = null
    private var sink: EventChannel.EventSink? = null
    private var node: Node? = null
    private var listeningNodeId: String? = null
    private val main = Handler(Looper.getMainLooper())

    private val onMessage = OnMessageReceivedListener { _, payload ->
        // SDK 回调线程不保证是主线程，EventSink 必须在主线程使用。
        val text = String(payload, Charsets.UTF_8)
        main.post { sink?.success(text) }
    }

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        methods = MethodChannel(binding.binaryMessenger, "hrk/vn-band").also {
            it.setMethodCallHandler(this)
        }
        events = EventChannel(binding.binaryMessenger, "hrk/vn-band/events").also {
            it.setStreamHandler(this)
        }
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        methods?.setMethodCallHandler(null)
        events?.setStreamHandler(null)
        methods = null
        events = null
        sink = null
        detachListener()
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        sink = events
    }

    override fun onCancel(arguments: Any?) {
        sink = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            // 连接整条 Task 链套总超时守卫：xms-wearable 的 Task 在部分机型上
            // 可能永远不回调，超时统一报「连接超时」而不是让 Dart 侧干等。
            "connect" -> connect(TimeoutResult(result, main, 15_000L))
            "send" -> {
                val text = call.argument<String>("message")
                if (text == null) {
                    result.error("bad_args", "缺少 message", null)
                } else {
                    send(text, result)
                }
            }
            "disconnect" -> {
                detachListener()
                node = null
                result.success(null)
            }
            "probe" -> probe(result)
            "appInstalled" -> {
                val current = node
                if (current == null) {
                    result.error("no_node", "尚未连接手环", null)
                    return
                }
                Wearable.getNodeApi(context).isWearAppInstalled(current.id)
                    .addOnSuccessListener { result.success(it) }
                    .addOnFailureListener { result.error("check_failed", it.message, null) }
            }
            else -> result.notImplemented()
        }
    }

    /**
     * 带总超时的 Result 守卫：任一 Task 链卡死时按超时回错误，
     * 只允许一次回包（后到的 success/error 丢弃）。
     */
    private class TimeoutResult(
        private val delegate: MethodChannel.Result,
        handler: Handler,
        timeoutMs: Long,
    ) : MethodChannel.Result {
        private val done = AtomicBoolean(false)
        private val timeoutRunnable = Runnable {
            if (done.compareAndSet(false, true)) {
                delegate.error(
                    "connect_timeout",
                    "连接超时：请确认手环在连接列表、小米运动健康保持后台运行",
                    null,
                )
            }
        }

        init {
            handler.postDelayed(timeoutRunnable, timeoutMs)
        }

        override fun success(result: Any?) {
            if (done.compareAndSet(false, true)) delegate.success(result)
        }

        override fun error(errorCode: String, errorMessage: String?, errorDetails: Any?) {
            if (done.compareAndSet(false, true)) delegate.error(errorCode, errorMessage, errorDetails)
        }

        override fun notImplemented() {
            if (done.compareAndSet(false, true)) delegate.notImplemented()
        }
    }

    /**
     * 连接 / 重连，严格对齐弦电子书 `ConnectionHandler.reconnect`：
     *   destroy（清旧监听与绑定）→ connectedNodes → auth → isWearAppInstalled
     *   → launchWearApp → registerListener（等注册成功才回包）。
     *
     * 每次都全量重建，不再复用已绑定 node：手环端退到后台或 SDK 监听失效时，
     * 仅凭 connectedNodes 仍在列表就复用，会导致握手包发出去后永远收不到回包，
     * 表现为「点传输就卡在正在查找手环、反复重连后失败」。
     */
    private fun connect(result: MethodChannel.Result) {
        detachListener()
        node = null
        pickAndLaunch(result)
    }

    private fun pickAndLaunch(result: MethodChannel.Result) {
        Wearable.getNodeApi(context).connectedNodes
            .addOnSuccessListener { nodes ->
                if (nodes.isNullOrEmpty()) {
                    result.error(
                        "no_device",
                        "未找到已连接的手环：请先打开小米运动健康并连上手环，保持其后台运行",
                        null,
                    )
                    return@addOnSuccessListener
                }
                val target = nodes[0]
                val name = target.name ?: ""
                if (UNSUPPORTED_DEVICES.any { name.contains(it) }) {
                    result.error(
                        "unsupported_device",
                        "$name 暂不支持手环传输（该机型穿戴通道不支持）",
                        null,
                    )
                    return@addOnSuccessListener
                }
                launchApp(target, result)
            }
            .addOnFailureListener {
                result.error(
                    "node_failed",
                    "读取设备列表失败：请确认已安装小米运动健康并保持后台运行",
                    null,
                )
            }
    }

    /**
     * 连接分两条路径，差别只在授权弹窗什么时候出：
     *
     * - 已授权（重连常态）：查安装 → 拉起手环端 → 等接收页立稳 → 挂监听。
     * - 未授权（首连，或换包名/签名后授权被运动健康重置）：授权前 NodeApi
     *   调用一律 permission denied，先查安装会把流程掐死。所以先把手环端拉起来
     *   把屏幕唤醒，等约 0.3s 再询问授权，授权通过后才查安装状态。
     */
    private fun launchApp(target: Node, result: MethodChannel.Result) {
        val auth = Wearable.getAuthApi(context)
        val permissions = arrayOf<Permission?>(Permission.DEVICE_MANAGER)
        auth.checkPermissions(target.id, permissions)
            .addOnSuccessListener { granted ->
                val ok = granted != null && granted.isNotEmpty() && granted[0]
                if (ok) {
                    installAndLaunch(target, result)
                } else {
                    warmUpThenAuth(target, result)
                }
            }
            .addOnFailureListener {
                // 连权限查询都失败就按未授权处理：走拉起+询问，给用户授权的机会。
                warmUpThenAuth(target, result)
            }
    }

    private fun warmUpThenAuth(target: Node, result: MethodChannel.Result) {
        val nodeApi = Wearable.getNodeApi(context)
        // 未授权时 launchWearApp 也可能被拒：忽略失败——它的任务只是唤醒手环屏幕。
        nodeApi.launchWearApp(target.id, BAND_PUSH_PAGE)
            .addOnSuccessListener { askAuthThenFinish(target, result) }
            .addOnFailureListener { askAuthThenFinish(target, result) }
    }

    private fun askAuthThenFinish(target: Node, result: MethodChannel.Result) {
        main.postDelayed({
            Wearable.getAuthApi(context)
                .requestPermission(target.id, Permission.DEVICE_MANAGER)
                .addOnSuccessListener { installAndLaunch(target, result) }
                .addOnFailureListener {
                    result.error("auth_denied", "手环授权被拒绝，请在小米运动健康里允许本应用", null)
                }
        }, 300)
    }

    private fun installAndLaunch(target: Node, result: MethodChannel.Result) {
        val nodeApi = Wearable.getNodeApi(context)
        nodeApi.isWearAppInstalled(target.id)
            .addOnSuccessListener { installed ->
                if (!installed) {
                    result.error(
                        "app_missing",
                        "手环上未安装配套的 VN 引擎手环端：请先安装同签名的 rpk（vn-engine/tools/build-device.js --release）",
                        null,
                    )
                    return@addOnSuccessListener
                }
                nodeApi.launchWearApp(target.id, BAND_PUSH_PAGE)
                    .addOnSuccessListener {
                        // 等约 0.3s 让接收页立起来，再挂监听；监听注册成功后才回包，
                        // 避免 Dart 侧握手先于 addListener 发出、首包丢失。
                        main.postDelayed({
                            attachListener(target.id, onReady = {
                                node = target
                                result.success(mapOf("id" to target.id, "name" to target.name))
                            }, onError = { err ->
                                result.error(
                                    "listener_failed",
                                    "注册手环消息通道失败：$err。请确认小米运动健康后台运行、手环屏幕亮起后重试",
                                    null,
                                )
                            })
                        }, 300)
                    }
                    .addOnFailureListener { error ->
                        result.error(
                            "launch_failed",
                            "打开手环端失败：${error.message}。请确认手环屏幕亮起、未在运行其他小程序",
                            null,
                        )
                    }
            }
            .addOnFailureListener { error ->
                result.error(
                    "check_failed",
                    "检查手环应用失败：${error.message}。请确认小米运动健康在后台运行、并已授予本应用「读取应用信息」权限",
                    null,
                )
            }
    }

    /** 链路探活：仅供 Dart 侧的空闲看门狗兜底确认。 */
    private fun probe(result: MethodChannel.Result) {
        val current = node
        if (current == null) {
            result.success(false)
            return
        }
        Wearable.getNodeApi(context).connectedNodes
            .addOnSuccessListener { nodes ->
                val alive = nodes?.any { it.id == current.id } == true
                if (!alive) {
                    detachListener()
                    node = null
                }
                result.success(alive)
            }
            .addOnFailureListener { result.success(false) }
    }

    /**
     * 挂监听并等注册结果（对齐电子书 `Interconn.registerListener`）。
     * SDK 对重复注册会报 "You have registered"，按电子书做法视为成功。
     */
    private fun attachListener(
        nodeId: String,
        onReady: () -> Unit = {},
        onError: (String) -> Unit = {},
    ) {
        if (listeningNodeId == nodeId) {
            onReady()
            return
        }
        detachListener()
        Wearable.getMessageApi(context).addListener(nodeId, onMessage)
            .addOnSuccessListener {
                listeningNodeId = nodeId
                onReady()
            }
            .addOnFailureListener { error ->
                val msg = error.message.orEmpty()
                if (msg.contains("You have registered", ignoreCase = true)) {
                    listeningNodeId = nodeId
                    onReady()
                } else {
                    onError(msg)
                }
            }
    }

    private fun detachListener() {
        val id = listeningNodeId ?: return
        listeningNodeId = null
        Wearable.getMessageApi(context).removeListener(id)
    }

    private fun send(text: String, result: MethodChannel.Result) {
        val current = node
        if (current == null) {
            result.error("no_node", "尚未连接手环", null)
            return
        }
        Wearable.getMessageApi(context).sendMessage(current.id, text.toByteArray(Charsets.UTF_8))
            .addOnSuccessListener { result.success(null) }
            .addOnFailureListener { error ->
                // 一条消息发不出去通常意味着节点已经掉了：主动告诉 Dart 侧重连，
                // 而不是让它在 25s 分片超时里干等。
                val current2 = node
                if (current2 != null) {
                    detachListener()
                    node = null
                }
                emitLinkBroken(error.message ?: "send_failed")
                result.error("send_failed", error.message, null)
            }
    }

    /** 向 Dart 侧投递一条链路控制帧（tag 为保留名，不会与手环协议冲突）。 */
    private fun emitLinkBroken(reason: String) {
        val frame = JSONObject()
            .put("tag", "__link__")
            .put("event", "broken")
            .put("reason", reason)
            .toString()
        main.post { sink?.success(frame) }
    }
}
