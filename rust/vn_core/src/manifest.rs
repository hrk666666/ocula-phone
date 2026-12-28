use serde::{Deserialize, Serialize};

/// 包清单中的一个文件条目。
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct ManifestEntry {
    /// 包内相对路径（如 `scn/chunk001.txt`、`bg/school.img`）。
    pub path: String,
    /// 明文大小（字节）。
    pub size: u64,
    /// 明文 BLAKE3（小写十六进制）。
    pub blake3: String,
}

/// 包清单（`manifest.json`，明文，不含剧本正文）。
#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PackageManifest {
    /// 清单结构版本。
    pub schema: u32,
    /// 游戏唯一 id。
    pub game_id: String,
    /// 展示标题。
    #[serde(default)]
    pub title: String,
    /// 内容版本（单调递增）。
    pub version_code: u32,
    /// 导入该包所需的最低手机端 versionCode（0 表示不限制）。
    /// 旧包默认为 0，保持向后兼容；新包写入当前版本（如 261228），
    /// 低于该版本的客户端导入时拒绝并提示升级，避免新格式在旧端不可预料地失败。
    #[serde(default)]
    pub min_client_version_code: u32,
    /// 密钥标识（用于派生包口令）。
    pub key_id: String,
    /// 文件列表。
    pub file_list: Vec<ManifestEntry>,
}

impl PackageManifest {
    /// 校验清单自身是否自洽：不允许重复路径、不允许空文件列表。
    pub fn validate(&self) -> Result<(), crate::error::CoreError> {
        use crate::error::CoreError;
        if self.game_id.trim().is_empty() {
            return Err(CoreError::InvalidManifest("gameId 为空".into()));
        }
        if self.file_list.is_empty() {
            return Err(CoreError::InvalidManifest("fileList 为空".into()));
        }
        let mut seen = std::collections::HashSet::new();
        for e in &self.file_list {
            if e.path.trim().is_empty() {
                return Err(CoreError::InvalidManifest("存在空路径条目".into()));
            }
            if !seen.insert(e.path.as_str()) {
                return Err(CoreError::InvalidManifest(format!(
                    "重复路径: {}",
                    e.path
                )));
            }
        }
        Ok(())
    }
}
