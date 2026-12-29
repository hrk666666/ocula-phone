use std::fs::{self, File};
use std::io::{Cursor, Read, Seek, Write};
use std::path::{Component, Path, PathBuf};

use serde::Serialize;
use zip::result::ZipError;
use zip::ZipArchive;

use crate::checksum::{blake3_file, blake3_hex};
use crate::error::CoreError;
use crate::manifest::PackageManifest;
use crate::shell::{unwrap_payload, SHELL_ENTRY, SHELL_PASSWORD};

/// 明文清单文件名。
pub const MANIFEST_NAME: &str = "manifest.json";
/// 明文清单的 BLAKE3 指纹文件。
pub const MANIFEST_HASH_NAME: &str = "manifest.json.b3";

/// 包信息（只读清单，不解密正文）。
#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct PackageInfo {
    pub manifest: PackageManifest,
    pub manifest_blake3: String,
    pub entry_count: u32,
    pub total_size: u64,
}

/// 解压结果报告。
#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct ExtractReport {
    pub game_id: String,
    pub files_written: u32,
    pub files_skipped: u32,
    pub bytes_written: u64,
}

/// 解析相对路径并拒绝路径穿越 / 绝对路径。
fn sanitize_rel_path(raw: &str) -> Result<PathBuf, CoreError> {
    let p = Path::new(raw);
    if p.is_absolute() {
        return Err(CoreError::IllegalPath(raw.to_string()));
    }
    let mut out = PathBuf::new();
    for comp in p.components() {
        match comp {
            Component::Normal(seg) => out.push(seg),
            Component::CurDir => {}
            Component::ParentDir | Component::RootDir | Component::Prefix(_) => {
                return Err(CoreError::IllegalPath(raw.to_string()));
            }
        }
    }
    if out.as_os_str().is_empty() {
        return Err(CoreError::IllegalPath(raw.to_string()));
    }
    Ok(out)
}

/// 读明文 manifest.json 并校验 manifest.json.b3。
fn load_manifest<R: Read + Seek>(
    zip: &mut ZipArchive<R>,
) -> Result<(PackageManifest, String), CoreError> {
    let manifest_bytes = {
        let mut f = zip.by_name(MANIFEST_NAME).map_err(|e| match e {
            ZipError::FileNotFound => CoreError::MissingManifest,
            other => CoreError::Zip(other),
        })?;
        let mut buf = Vec::new();
        f.read_to_end(&mut buf)?;
        buf
    };

    let manifest_blake3 = blake3_hex(&manifest_bytes);

    // manifest.json.b3 必须存在且与 manifest 实际哈希一致。
    let stored_hash = {
        let mut f = zip.by_name(MANIFEST_HASH_NAME).map_err(|e| match e {
            ZipError::FileNotFound => CoreError::ManifestChecksumMismatch,
            other => CoreError::Zip(other),
        })?;
        let mut s = String::new();
        f.read_to_string(&mut s)?;
        s
    };

    if stored_hash.trim() != manifest_blake3 {
        return Err(CoreError::ManifestChecksumMismatch);
    }

    let manifest: PackageManifest = serde_json::from_slice(&manifest_bytes)?;
    manifest.validate()?;

    Ok((manifest, manifest_blake3))
}

/// 读取一个条目（必要时用口令解密）。
///
/// 明文条目（manifest）用 `by_name`；加密条目用 `by_name_decrypt`。
fn read_entry<R: Read + Seek>(
    zip: &mut ZipArchive<R>,
    name: &str,
    password: &str,
) -> Result<Vec<u8>, CoreError> {
    // 先按名字定位下标，用 by_index_raw 读条目元数据（不解密、不解压）。
    let index = zip
        .index_for_name(name)
        .ok_or_else(|| CoreError::EntryNotFound(name.to_string()))?;

    let encrypted = {
        let f = zip.by_index_raw(index)?;
        f.encrypted()
    };

    let mut out = Vec::new();
    if encrypted {
        if password.is_empty() {
            return Err(CoreError::PasswordRequired);
        }
        let mut f = zip
            .by_index_decrypt(index, password.as_bytes())
            .map_err(|e| match e {
                ZipError::FileNotFound => CoreError::EntryNotFound(name.to_string()),
                other => CoreError::Zip(other),
            })?;
        f.read_to_end(&mut out)?;
    } else {
        let mut f = zip.by_index(index).map_err(|e| match e {
            ZipError::FileNotFound => CoreError::EntryNotFound(name.to_string()),
            other => CoreError::Zip(other),
        })?;
        f.read_to_end(&mut out)?;
    }
    Ok(out)
}

/// 原子写入：写同目录临时文件 → sync_all → rename 覆盖。
///
/// 直接 `fs::write` 是截断后原地写，崩溃/断电会留下半截文件；
/// 这里保证目标文件要么是旧版本、要么是完整的新版本。
fn atomic_write(target: &Path, data: &[u8]) -> Result<(), CoreError> {
    let parent = target.parent().unwrap_or_else(|| Path::new("."));
    let file_name = target
        .file_name()
        .and_then(|n| n.to_str())
        .unwrap_or("file");
    let tmp = parent.join(format!(".{file_name}.tmp"));

    {
        let mut f = File::create(&tmp)?;
        f.write_all(data)?;
        f.sync_all()?;
    }
    fs::rename(&tmp, target)?;
    Ok(())
}

/// 打开包并返回内层内容 ZIP。
///
/// 兼容两种格式：
/// - v2：明文 `manifest.json` + `manifest.json.b3` + 各条目 AES-256，直接返回外层；
/// - v3：外层单条目 `d` 加密壳（隐藏清单与条目名、带随机填充），解开后返回内层内容 ZIP。
pub fn open_archive(package_path: &str) -> Result<ZipArchive<Cursor<Vec<u8>>>, CoreError> {
    let raw = fs::read(package_path)?;
    let mut outer = ZipArchive::new(Cursor::new(raw))?;
    if outer.by_name(MANIFEST_NAME).is_ok() {
        return Ok(outer);
    }
    let payload = read_entry(&mut outer, SHELL_ENTRY, SHELL_PASSWORD)?;
    let inner = unwrap_payload(&payload)?;
    Ok(ZipArchive::new(Cursor::new(inner))?)
}

/// 只读包信息（不解密正文；v3 仅解开外层元数据包壳）。
pub fn inspect_package(package_path: &str) -> Result<PackageInfo, CoreError> {
    let mut zip = open_archive(package_path)?;
    let (manifest, manifest_blake3) = load_manifest(&mut zip)?;

    let total_size: u64 = manifest.file_list.iter().map(|e| e.size).sum();
    let entry_count = manifest.file_list.len() as u32;

    Ok(PackageInfo {
        manifest,
        manifest_blake3,
        entry_count,
        total_size,
    })
}

/// 解密 + 解压整个包到 `output_dir`。
///
/// - `password`：包口令（方案 B：口令由调用方按 keyId 派生后传入）。
/// - `force`：为 false 时，若目标文件已存在且 BLAKE3 一致则跳过（幂等/断点续解）。
///
/// 每个文件写前校验 BLAKE3，写时原子 rename；任一文件失败即返回错误。
pub fn extract_package(
    package_path: &str,
    output_dir: &str,
    password: &str,
    force: bool,
) -> Result<ExtractReport, CoreError> {
    let mut zip = open_archive(package_path)?;
    let (manifest, _manifest_blake3) = load_manifest(&mut zip)?;

    let out_root = PathBuf::from(output_dir);
    fs::create_dir_all(&out_root)?;

    let mut files_written: u32 = 0;
    let mut files_skipped: u32 = 0;
    let mut bytes_written: u64 = 0;

    for entry in &manifest.file_list {
        let rel = sanitize_rel_path(&entry.path)?;
        let target = out_root.join(&rel);

        if !force && target.exists() {
            if let Ok(existing) = blake3_file(&target) {
                if existing.eq_ignore_ascii_case(&entry.blake3) {
                    files_skipped += 1;
                    continue;
                }
            }
        }

        let data = read_entry(&mut zip, &entry.path, password)?;

        // 文件级校验：明文 BLAKE3 必须与清单一致。
        let actual = blake3_hex(&data);
        if !actual.eq_ignore_ascii_case(&entry.blake3) {
            return Err(CoreError::ChecksumMismatch {
                path: entry.path.clone(),
                expected: entry.blake3.clone(),
                actual,
            });
        }
        if data.len() as u64 != entry.size {
            return Err(CoreError::ChecksumMismatch {
                path: entry.path.clone(),
                expected: format!("size={}", entry.size),
                actual: format!("size={}", data.len()),
            });
        }

        if let Some(parent) = target.parent() {
            fs::create_dir_all(parent)?;
        }
        atomic_write(&target, &data)?;

        bytes_written += data.len() as u64;
        files_written += 1;
    }

    Ok(ExtractReport {
        game_id: manifest.game_id.clone(),
        files_written,
        files_skipped,
        bytes_written,
    })
}
