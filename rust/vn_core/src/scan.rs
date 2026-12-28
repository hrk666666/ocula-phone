//! 目录扫描：生成可传手环的内容清单（相对路径 + 字节数 + BLAKE3）。
//!
//! 解压/导入完成后由手机端调用一次，得到与 `.vpkg` 的 `manifest.json`
//! `fileList` 同构的清单（手环 `startGameTransfer` 的 `files` 字段直接吃它）。

use std::fs;
use std::path::{Path, PathBuf};

use crate::checksum::blake3_file;

/// 一个待传文件的清单条目。字段与手环端 `gamefile.js` 的清单条目一一对应。
#[derive(Debug, Clone)]
pub struct ScannedFile {
    /// 相对扫描根的路径，统一用 `/` 分隔。
    pub path: String,
    pub size: u64,
    /// 小写十六进制 BLAKE3（流式计算）。
    pub blake3: String,
}

/// 递归扫描目录并按路径字典序返回。
pub fn scan_dir(root: &Path) -> std::io::Result<Vec<ScannedFile>> {
    let mut out: Vec<ScannedFile> = Vec::new();
    if !root.is_dir() {
        return Ok(out);
    }
    let mut stack: Vec<PathBuf> = vec![root.to_path_buf()];
    while let Some(dir) = stack.pop() {
        for entry in fs::read_dir(&dir)? {
            let entry = entry?;
            let path = entry.path();
            let file_type = entry.file_type()?;
            if file_type.is_dir() {
                stack.push(path);
                continue;
            }
            if !file_type.is_file() {
                continue;
            }
            let size = entry.metadata()?.len();
            let digest = blake3_file(&path)?;
            let rel = path.strip_prefix(root).unwrap_or(&path);
            let rel_path = rel
                .components()
                .map(|c| c.as_os_str().to_string_lossy().into_owned())
                .collect::<Vec<String>>()
                .join("/");
            out.push(ScannedFile {
                path: rel_path,
                size,
                blake3: digest,
            });
        }
    }
    out.sort_by(|a, b| a.path.cmp(&b.path));
    Ok(out)
}
