//! flutter_rust_bridge 的 API 入口。
//!
//! 只做薄包装：把 `CoreError` 转成可跨 FFI 的字符串，具体逻辑在 `package`。
//! `api` 下的函数签名即 Dart 侧生成的调用签名。

use crate::pack::{pack_dir as pack_dir_impl, PackReport};
use crate::package::{extract_package as extract_package_impl, inspect_package as inspect_package_impl};
use crate::package::{ExtractReport, PackageInfo};
use crate::scan::{scan_dir as scan_dir_impl, ScannedFile};

/// 只读包信息：v3 先解开外层壳，再解析内层 manifest 并校验 manifest.json.b3，不解密正文。
pub fn inspect_package(package_path: String) -> Result<PackageInfo, String> {
    inspect_package_impl(&package_path).map_err(|e| e.to_string())
}

/// 解密并逐文件解压到 `output_dir`。
///
/// `force = false` 时，目标文件已存在且 BLAKE3 一致则跳过（幂等、断点续解）。
pub fn extract_package(
    package_path: String,
    output_dir: String,
    password: String,
    force: bool,
) -> Result<ExtractReport, String> {
    extract_package_impl(&package_path, &output_dir, &password, force).map_err(|e| e.to_string())
}

/// 扫描已解密目录，生成内容清单（相对路径 / 字节数 / BLAKE3）。
///
/// 手环 `startGameTransfer` 的 `files` 字段直接用返回结果，无需 Dart 侧
/// 再次读文件算哈希。
pub fn scan_dir(root: String) -> Result<Vec<ScannedFile>, String> {
    scan_dir_impl(std::path::Path::new(&root)).map_err(|e| e.to_string())
}

/// 按 `gameId` + `keyId` 派生包口令（手机端不接触主密钥）。
pub fn package_password(game_id: String, key_id: String) -> String {
    crate::crypto::derive_package_password(&game_id, &key_id)
}

/// 打包：把已就绪的内容目录打成 v3 标准 `.zip`（外层单条目加密壳 + 内层 AES-256 内容包）。
///
/// 发布侧用（`examples/pack.rs` 或 App 内导出）；口令由 `packagePassword`
/// 派生后传入，两端一致。
#[allow(clippy::too_many_arguments)]
pub fn pack_dir(
    src_dir: String,
    game_id: String,
    title: String,
    version_code: u32,
    key_id: String,
    password: String,
    out_path: String,
) -> Result<PackReport, String> {
    pack_dir_impl(
        std::path::Path::new(&src_dir),
        &game_id,
        &title,
        version_code,
        &key_id,
        &password,
        std::path::Path::new(&out_path),
    )
    .map_err(|e| e.to_string())
}
