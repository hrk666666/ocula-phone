use thiserror::Error;

/// 核心库统一错误类型。
///
/// 库代码用 `thiserror` 的分枚举（不是 `Box<dyn Error>`），方便调用方
/// 按变体做差异化处理；跨 FFI 边界时由 `api` 层转成字符串。
#[derive(Debug, Error)]
pub enum CoreError {
    #[error("IO 错误: {0}")]
    Io(#[from] std::io::Error),

    #[error("ZIP 解析失败: {0}")]
    Zip(#[from] zip::result::ZipError),

    #[error("JSON 解析失败: {0}")]
    Json(#[from] serde_json::Error),

    #[error("包内缺少 manifest.json")]
    MissingManifest,

    #[error("manifest.json.b3 校验失败：清单被篡改或损坏")]
    ManifestChecksumMismatch,

    #[error("清单不合法：{0}")]
    InvalidManifest(String),

    #[error("包内缺少清单声明的文件: {0}")]
    EntryNotFound(String),

    #[error("非法路径（路径穿越/绝对路径）: {0}")]
    IllegalPath(String),

    #[error("文件校验失败: {path}（期望 {expected}，实际 {actual}）")]
    ChecksumMismatch {
        path: String,
        expected: String,
        actual: String,
    },

    #[error("口令为空，无法解密加密条目")]
    PasswordRequired,
}
