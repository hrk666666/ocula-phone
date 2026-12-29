//! 外层混淆壳（v3）。
//!
//! 目的：让网盘侧只能看到「一个标准 .zip 里有一个加密条目 d」，
//! 读不到作品标题、清单、条目路径与内部文件哈希，且每次打包的
//! 字节大小与内容都不同，无法与旧版包做元数据指纹关联。
//!
//! 结构（外层 ZIP，WinZip AE-2 / AES-256，Storer，条目名固定 `d`）：
//!   MAGIC(8) | PAD_LEN(u32 LE) | PAD(random bytes) | INNER_ZIP
//!
//! INNER_ZIP 是标准加密内容包：明文 manifest.json + manifest.json.b3 +
//! 各条目 AES-256（口令由 derive_package_password(gameId, keyId) 派生）。
//! 壳口令是固定常量，只用于隐藏元数据、打断指纹关联，不作为 DRM；
//! 正文保护仍由内层派生口令提供。

use std::fs::File;
use std::io::{Read, Write};
use std::path::Path;
use std::time::{SystemTime, UNIX_EPOCH};

use zip::write::FileOptions;
use zip::{AesMode, CompressionMethod, ZipWriter};

use crate::error::CoreError;

pub const SHELL_MAGIC: &[u8; 8] = b"OCULAV3\0";
pub const SHELL_ENTRY: &str = "d";
pub const SHELL_PASSWORD: &str = "ocula-shell-v3-metadata-wrapper";

/// 随机填充区间：64 KiB ~ 1 MiB（打散与旧包的体积关联）。
const PAD_MIN: usize = 64 * 1024;
const PAD_MAX: usize = 1024 * 1024;

/// 从系统熵池取随机字节；不可用时回退到时间 + pid 的 BLAKE3 流。
fn random_bytes(len: usize) -> Result<Vec<u8>, CoreError> {
    if let Ok(mut f) = File::open("/dev/urandom") {
        let mut buf = vec![0u8; len];
        f.read_exact(&mut buf)?;
        return Ok(buf);
    }
    let nanos = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_nanos())
        .unwrap_or(0);
    let seed = format!("{nanos}:{}:{}", std::process::id(), len);
    let mut out = Vec::with_capacity(len);
    let mut counter = 0u32;
    while out.len() < len {
        let block = blake3::hash(format!("{seed}:{counter}").as_bytes());
        out.extend_from_slice(block.as_bytes());
        counter += 1;
    }
    out.truncate(len);
    Ok(out)
}

/// 生成随机填充长度，并构造壳 payload。
fn build_payload(inner_zip: &[u8]) -> Result<Vec<u8>, CoreError> {
    let raw = random_bytes(4)?;
    let roll = u32::from_le_bytes([raw[0], raw[1], raw[2], raw[3]]) as usize;
    let pad_len = PAD_MIN + (roll % (PAD_MAX - PAD_MIN));
    let pad = random_bytes(pad_len)?;

    let mut payload = Vec::with_capacity(12 + pad_len + inner_zip.len());
    payload.extend_from_slice(SHELL_MAGIC);
    payload.extend_from_slice(&(pad_len as u32).to_le_bytes());
    payload.extend_from_slice(&pad);
    payload.extend_from_slice(inner_zip);
    Ok(payload)
}

/// 把内层加密内容包包装成外层单条目加密 ZIP，原子写入 `out_path`。
pub fn write_shell(inner_zip: &[u8], out_path: &Path) -> Result<(), CoreError> {
    let payload = build_payload(inner_zip)?;
    if let Some(parent) = out_path.parent() {
        std::fs::create_dir_all(parent)?;
    }
    let tmp_path = out_path.with_extension("zip.tmp");
    {
        let file = File::create(&tmp_path)?;
        let mut zw = ZipWriter::new(file);
        let enc: FileOptions<'_, '_, ()> = FileOptions::default()
            .compression_method(CompressionMethod::Stored)
            .with_aes_encryption(AesMode::Aes256, SHELL_PASSWORD);
        zw.start_file(SHELL_ENTRY, enc)?;
        zw.write_all(&payload)?;
        zw.finish()?;
    }
    std::fs::rename(&tmp_path, out_path)?;
    let _ = std::fs::remove_file(&tmp_path);
    Ok(())
}

/// 从壳 payload 中剥离 MAGIC 与随机填充，返回内层 ZIP 字节。
pub fn unwrap_payload(payload: &[u8]) -> Result<Vec<u8>, CoreError> {
    if payload.len() < 12 || &payload[..8] != SHELL_MAGIC {
        return Err(CoreError::InvalidManifest(
            "不是有效的目遇 v3 加密壳".into(),
        ));
    }
    let pad_len = u32::from_le_bytes(payload[8..12].try_into().unwrap()) as usize;
    let start = 12usize
        .checked_add(pad_len)
        .ok_or_else(|| CoreError::InvalidManifest("填充长度溢出".into()))?;
    if start > payload.len() {
        return Err(CoreError::InvalidManifest("填充长度超出包体".into()));
    }
    Ok(payload[start..].to_vec())
}
