//! 打包：把解密态的目录打成标准 `.zip`（与 `package.rs` 的读取逻辑对称）。
//!
//! v3 格式（外层混淆壳 + 内层内容包）：
//!   外层 ZIP：单条目 `d`，WinZip AE-2 / AES-256 + Stored，
//!             内容 = MAGIC + 随机填充长度 + 随机填充 + 内层 ZIP
//!   内层 ZIP：manifest.json / manifest.json.b3 明文 + 其余条目 AES-256 加密
//!
//! 外层壳口令固定、只隐藏元数据（作品名/清单/条目路径）并打散体积指纹；
//! 正文保护仍由 `derive_package_password(gameId, keyId)` 派生的内层口令提供。
//! 每次打包的随机填充与随机 salt 都不同，避免与旧版包产生字节/大小关联。

use std::fs;
use std::io::{Cursor, Write};
use std::path::{Path, PathBuf};

use serde::Serialize;
use zip::write::FileOptions;
use zip::{AesMode, CompressionMethod, ZipWriter};

use crate::checksum::{blake3_file, blake3_hex};
use crate::error::CoreError;
use crate::manifest::{ManifestEntry, PackageManifest};
use crate::package::{MANIFEST_HASH_NAME, MANIFEST_NAME};
use crate::shell::write_shell;

/// 新包要求的最低手机端 versionCode（与首个支持 v3 外壳的 `26.12.30+261230` 对齐）。
/// 低于该版本的客户端无法解开 v3 外壳，导入时会被拒绝并提示升级。
pub const MIN_CLIENT_VERSION_CODE: u32 = 261230;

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
    // 内层内容包（明文清单 + 各条目 AES-256），完全兼容旧格式读取逻辑。
    let inner_zip = {
        let mut zw = ZipWriter::new(Cursor::new(Vec::new()));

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
        zw.finish()?.into_inner()
    };

    // 外层单条目加密壳 + 随机填充，原子写入 out_path。
    write_shell(&inner_zip, out_path)?;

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
