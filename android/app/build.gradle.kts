import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// 小米穿戴 SDK（xms-wearable 1.4）：放入 libs/ 后才参与编译（见 VnBandPlugin.kt 注释）。
// 未放入时 APK 仍可构建，传输页降级提示「当前平台不支持手环传输」。
val wearableAar = file("libs/xms-wearable-lib_1.4_release.aar")

// 发布签名：android/key.properties（不入库）指向 PKCS12 keystore。
// 与手环端 vn-engine/sign/{private,certificate}.pem 同一密钥对——穿戴 interconnect
// 要求 APK 与 rpk 签名一致。properties 缺失时退回 debug 签名，保证本地仍能构建。
val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}

android {
    namespace = "com.hrk.vn.band"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // 与手环 rpk 的 package 必须完全一致（穿戴 interconnect 硬约束）
        applicationId = "com.hrk.vn.band"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    sourceSets {
        getByName("main") {
            if (wearableAar.exists()) {
                java.srcDir("src/wearable/kotlin")
            }
        }
    }

    signingConfigs {
        create("release") {
            if (keystorePropertiesFile.exists()) {
                storeFile = rootProject.file(keystoreProperties.getProperty("storeFile"))
                storePassword = keystoreProperties.getProperty("storePassword")
                keyAlias = keystoreProperties.getProperty("keyAlias")
                keyPassword = keystoreProperties.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            // 有 key.properties 用正式发布密钥（与手环 rpk 同一证书）；
            // 否则退回 debug 签名，仅用于本地验证构建。
            signingConfig = if (keystorePropertiesFile.exists() && keystoreProperties.getProperty("storeFile") != null) {
                signingConfigs.getByName("release")
            } else {
                signingConfigs.getByName("debug")
            }
            // Flutter 的 release 构建会跑 R8；VnBandPlugin 是反射注册的，不 keep 会被裁掉。
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro",
            )
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}

dependencies {
    if (wearableAar.exists()) {
        implementation(files(wearableAar))
    }
}
