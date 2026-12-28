//! 包口令派生（对应 PHONE_DESIGN_v2 §1.4 / §5 的密钥设计）。
//!
//! 决策：内置主密钥 + 按 `gameId`/`keyId` 派生，离线可解密；单个包泄露不波及其他
//! 游戏。主密钥编译进 Rust 核心，不落明文配置文件（可逆向，不是 DRM）。
//!
//! 派生方式：`BLAKE3 derive_key(context = "vn-pack-v1:<gameId>:<keyId>", key_material = 主密钥)`，
//! 输出 32 字节再转十六进制作为 ZIP AES-256 口令（WinZip AE-2）。

/// 内置主密钥（占位值；上线前替换为正式主密钥，换主密钥需随 App 更新）。
const MASTER_KEY: &[u8] = b"vn-pack-master-key-v1-placeholder-replace-before-release";

/// 按 `gameId` + `keyId` 派生包口令（64 位小写十六进制）。
pub fn derive_package_password(game_id: &str, key_id: &str) -> String {
    let context = format!("vn-pack-v1:{}:{}", game_id, key_id);
    let derived = blake3::derive_key(&context, MASTER_KEY);
    blake3::Hash::from_bytes(derived).to_hex().to_string()
}
