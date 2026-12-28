//! 打包：把解密态的目录打成 `.vpkg`（与 `package.rs` 的读取逻辑对称）。
//!
//! 格式（`PHONE_DESIGN_v2` §4）：
//!   manifest.json        明文，`PackageManifest`（camelCase）
//!   manifest.json.b3     明文，manifest 字节的 BLAKE3 十六进制
//!   其余条目              WinZip AE-2 / AES-256 + deflate，条目名即相对路径
//!
//! 与读取端一致：清单里只有 `path/size/blake3`，不含内容；清单被篡改会被
//! `manifest.json.b3` 拦下。写入先落 `.tmp` 再 rename，避免留下半截包。

use std::fs::{self, File};
use std::io::Write;
use std::path::{Path, PathBuf};

use serde::Serialize;
use zip::write::FileOptions;
use zip::{AesMode, CompressionMethod, ZipWriter};

use crate::checksum::{blake3_file, blake3_hex};
use crate::error::CoreError;
use crate::manifest::{ManifestEntry, PackageManifest};
use crate::package::{MANIFEST_HASH_NAME, MANIFEST_NAME};

/// 新包要求的最低手机端 versionCode（与 `pubspec.yaml` 的 `26.12.28+261228` 对齐）。
/// 低于该版本的客户端无法识别 `.zip` 后缀与最低版本校验，导入时会被拒绝并提示升级。
pub const MIN_CLIENT_VERSION_CODE: u32 = 261228;

/// 打包结果（供发布脚本填 `catalog.json` 的 `package` 字段）。
#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct PackReport {
    pub game_id: String,
    pub schema: u32,
    /// 包文件字节数。
    pub size: u64,
    /// 包文件的 BLAKE3（小写十六进制）。
    pub blake3: String,
    /// 条目数。
    pub file_count: u32,
    /// 明文总字节数（解压后）。
    pub total_size: u64,
}

/// 递归收集目录下所有文件（相对路径用 `/` 分隔，按路径排序保证可复现）。
fn collect_files(root: &Path, dir: &Path, out: &mut Vec<(String, PathBuf)>) -> Result<(), CoreError> {
    let mut entries: Vec<_> = fs::read_dir(dir)?.collect::<Result<Vec<_>, _>>()?;
    entries.sort_by_key(|e| e.path());
    for entry in entries {
        let path = entry.path();
        let meta = entry.metadata()?;
        if meta.is_dir() {
            collect_files(root, &path, out)?;
        } else if meta.is_file() {
            let rel = path
                .strip_prefix(root)
                .map_err(|_| CoreError::IllegalPath(path.display().to_string()))?;
            let rel_str = rel
                .components()
                .map(|c| c.as_os_str().to_string_lossy())
                .collect::<Vec<_>>()
                .join("/");
            out.push((rel_str, path));
        }
    }
    Ok(())
}

/// 把 `src_dir` 打成 `out_path`。
///
/// - `password`：AES-256 口令（调用方用 `derive_package_password` 派生）。
/// - manifest 的 `schema` 固定为 2（与清单 schema 对齐）。
/// - 已存在的 `out_path` 会被覆盖；写入走同目录 `.tmp` 再原子 rename。
pub fn pack_dir(
    src_dir: &Path,
    game_id: &str,
    title: &str,
    version_code: u32,
    key_id: &str,
    password: &str,
    out_path: &Path,
) -> Result<PackReport, CoreError> {
    if game_id.trim().is_empty() {
        return Err(CoreError::InvalidManifest("gameId 为空".into()));
    }
    if password.is_empty() {
        return Err(CoreError::PasswordRequired);
    }
    if !src_dir.is_dir() {
        return Err(CoreError::InvalidManifest(format!(
            "源目录不存在: {}",
            src_dir.display()
        )));
    }

    let mut files: Vec<(String, PathBuf)> = Vec::new();
    collect_files(src_dir, src_dir, &mut files)?;
    if files.is_empty() {
        return Err(CoreError::InvalidManifest("源目录为空".into()));
    }

    // 先算清单（流式哈希 + 大小），manifest 里不含正文。
    let mut file_list: Vec<ManifestEntry> = Vec::with_capacity(files.len());
    let mut total_size: u64 = 0;
    for (rel, abs) in &files {
        let size = fs::metadata(abs)?.len();
        total_size += size;
        file_list.push(ManifestEntry {
            path: rel.clone(),
            size,
            blake3: blake3_file(abs)?,
        });
    }
    let manifest = PackageManifest {
        schema: 2,
        game_id: game_id.to_string(),
        title: title.to_string(),
        version_code,
        min_client_version_code: MIN_CLIENT_VERSION_CODE,
        key_id: key_id.to_string(),
        file_list,
    };
    manifest.validate()?;
    let manifest_bytes = serde_json::to_vec(&manifest)?;
    let manifest_hash = blake3_hex(&manifest_bytes);

    if let Some(parent) = out_path.parent() {
        fs::create_dir_all(parent)?;
    }
    let tmp_path = out_path.with_extension("zip.tmp");
    {
        let file = File::create(&tmp_path)?;
        let mut zw = ZipWriter::new(file);

        let plain: FileOptions<'_, '_, ()> =
            FileOptions::default().compression_method(CompressionMethod::Deflated);
        zw.start_file(MANIFEST_NAME, plain)?;
        zw.write_all(&manifest_bytes)?;
        zw.start_file(MANIFEST_HASH_NAME, plain)?;
        zw.write_all(manifest_hash.as_bytes())?;

        let enc: FileOptions<'_, '_, ()> = FileOptions::default()
            .compression_method(CompressionMethod::Deflated)
            .with_aes_encryption(AesMode::Aes256, password);
        for (rel, abs) in &files {
            zw.start_file(rel.as_str(), enc)?;
            zw.write_all(&fs::read(abs)?)?;
        }
        zw.finish()?;
    }

    // 原子替换（同目录 rename）
    fs::rename(&tmp_path, out_path)?;
    let _ = fs::remove_file(&tmp_path);

    let size = fs::metadata(out_path)?.len();
    Ok(PackReport {
        game_id: game_id.to_string(),
        schema: 2,
        size,
        blake3: blake3_file(out_path)?,
        file_count: files.len() as u32,
        total_size,
    })
}
