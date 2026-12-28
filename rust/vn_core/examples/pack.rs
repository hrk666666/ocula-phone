//! 把电脑上的游戏内容目录打成 `.vpkg`（发布用 CLI）。
//!
//! 用法：
//!   cargo run --example pack -- \
//!     --src <内容目录> --game-id <id> --title <标题> --version-code <整数> \
//!     --key-id k01 --out <输出.vpkg> [--password <口令>]
//!
//! 不传 `--password` 时用 `vn_core::derive_package_password(game_id, key_id)` 派生，
//! 与手机端 App 导入时派生的一致。

use std::path::Path;
use std::process::ExitCode;

use vn_core::pack_dir;

fn arg(args: &[String], name: &str) -> Option<String> {
    let flag = format!("--{name}");
    args.iter()
        .position(|a| a == &flag)
        .and_then(|i| args.get(i + 1))
        .cloned()
}

fn main() -> ExitCode {
    let args: Vec<String> = std::env::args().skip(1).collect();
    let Some(src) = arg(&args, "src") else {
        eprintln!("缺少 --src");
        return ExitCode::from(2);
    };
    let Some(game_id) = arg(&args, "game-id") else {
        eprintln!("缺少 --game-id");
        return ExitCode::from(2);
    };
    let Some(out) = arg(&args, "out") else {
        eprintln!("缺少 --out");
        return ExitCode::from(2);
    };
    let title = arg(&args, "title").unwrap_or_default();
    let key_id = arg(&args, "key-id").unwrap_or_else(|| "k01".to_string());
    let version_code: u32 = arg(&args, "version-code")
        .and_then(|s| s.parse().ok())
        .unwrap_or(1);
    let password = arg(&args, "password")
        .unwrap_or_else(|| vn_core::derive_package_password(&game_id, &key_id));

    match pack_dir(
        Path::new(&src),
        &game_id,
        &title,
        version_code,
        &key_id,
        &password,
        Path::new(&out),
    ) {
        Ok(report) => {
            println!(
                "gameId={} files={} size={} totalSize={} blake3={}",
                report.game_id, report.file_count, report.size, report.total_size, report.blake3
            );
            ExitCode::SUCCESS
        }
        Err(e) => {
            eprintln!("打包失败：{e}");
            ExitCode::from(1)
        }
    }
}
