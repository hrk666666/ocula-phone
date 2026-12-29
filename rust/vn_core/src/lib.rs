//! vn_core：VN 游戏包（加密 ZIP）的解析、校验与逐文件解压核心。
//!
//! 纯 Rust 库，不依赖 Flutter；FFI 入口在 [`api`] 模块（flutter_rust_bridge）。

mod frb_generated; /* AUTO INJECTED BY flutter_rust_bridge. This line may not be accurate, and you can change it according to your needs. */

pub mod api;
pub mod checksum;
pub mod crypto;
pub mod error;
pub mod manifest;
pub mod package;
pub mod pack;
pub mod scan;
pub mod shell;

pub use crypto::derive_package_password;
pub use error::CoreError;
pub use manifest::{ManifestEntry, PackageManifest};
pub use package::{extract_package, inspect_package, ExtractReport, PackageInfo};
pub use pack::{pack_dir, PackReport};
pub use scan::{scan_dir, ScannedFile};
