//! 校验一个 `.vpkg`：读明文清单 → 用派生口令解密解压到指定目录 → 打印摘要 JSON。
//!
//! 用法：
//!   cargo run --release --example verify -- <package.vpkg> <out_dir>
//!
//! 口令默认由 `vn_core::derive_package_password(gameId, keyId)` 派生（与 App 导入一致）。
//! 输出单行 JSON：{gameId,title,versionCode,keyId,entryCount,manifestBlake3,filesWritten,bytesWritten}
//! 供发布脚本与自动化测试逐文件比对。


use std::process::ExitCode;

use vn_core::package::{extract_package, inspect_package};

fn main() -> ExitCode {
    let args: Vec<String> = std::env::args().skip(1).collect();
    if args.len() < 2 {
        eprintln!("用法：verify <package.vpkg> <out_dir>");
        return ExitCode::from(2);
    }
    let pkg = &args[0];
    let out = &args[1];

    let info = match inspect_package(pkg) {
        Ok(i) => i,
        Err(e) => {
            eprintln!("读取清单失败：{e}");
            return ExitCode::from(1);
        }
    };
    let m = &info.manifest;
    let password = vn_core::derive_package_password(&m.game_id, &m.key_id);
    let report = match extract_package(pkg, out, &password, false) {
        Ok(r) => r,
        Err(e) => {
            eprintln!("解密解压失败：{e}");
            return ExitCode::from(1);
        }
    };
    println!(
        "{{\"gameId\":\"{}\",\"title\":\"{}\",\"versionCode\":{},\"keyId\":\"{}\",\"entryCount\":{},\"manifestBlake3\":\"{}\",\"fileCount\":{},\"totalSize\":{},\"filesWritten\":{},\"filesSkipped\":{},\"bytesWritten\":{}}}",
        m.game_id,
        m.title.replace('\\', "\\\\").replace('"', "\\\""),
        m.version_code,
        m.key_id,
        info.entry_count,
        info.manifest_blake3,
        m.file_list.len(),
        m.file_list.iter().map(|e| e.size).sum::<u64>(),
        report.files_written,
        report.files_skipped,
        report.bytes_written,
    );
    ExitCode::SUCCESS
}
