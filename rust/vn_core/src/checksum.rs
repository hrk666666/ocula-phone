use std::fs::File;
use std::io::{BufReader, Read};
use std::path::Path;

/// 计算内存数据的 BLAKE3（小写十六进制）。
pub fn blake3_hex(data: &[u8]) -> String {
    blake3::hash(data).to_hex().to_string()
}

/// 计算磁盘文件的 BLAKE3（流式，不整文件读入内存）。
///
/// 大文件（背景图/立绘）可能有数 MB，流式读取可避免内存峰值。
pub fn blake3_file(path: impl AsRef<Path>) -> std::io::Result<String> {
    let mut reader = BufReader::new(File::open(path)?);
    let mut hasher = blake3::Hasher::new();
    let mut buf = [0u8; 64 * 1024];
    loop {
        let n = reader.read(&mut buf)?;
        if n == 0 {
            break;
        }
        hasher.update(&buf[..n]);
    }
    Ok(hasher.finalize().to_hex().to_string())
}
