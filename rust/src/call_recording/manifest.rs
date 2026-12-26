//! 通话分轨录制会话清单（`session.yhrec.json`）数据结构与读写。
//! 所有轨道起止与房间事件统一使用相对录制起始时刻的单调毫秒时间码（`timeMs` / `startMs` / `endMs`），
//! 确保事后单轨重渲染或多轨封装时严格对齐、不产生错位。
use serde::{Deserialize, Serialize};
use std::{fs, path::Path};

pub const MANIFEST_VERSION: u32 = 2;

#[derive(Clone, Debug, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct RecordingManifest {
    pub version: u32,
    pub session_id: String,
    pub title: String,
    pub record_video: bool,
    pub landscape: bool,
    pub started_unix_ms: u64,
    pub duration_ms: u64,
    #[serde(default)]
    pub participants: Vec<RecordedParticipant>,
    #[serde(default)]
    pub tracks: Vec<RecordedTrackMeta>,
    #[serde(default)]
    pub events: Vec<TimelineEvent>,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct RecordedParticipant {
    pub user_id: String,
    pub name: String,
    #[serde(default)]
    pub avatar_url: String,
    /// 相对于会话目录的头像缓存文件路径（如 `avatars/<uid>.bin`）。
    #[serde(default)]
    pub avatar_file: String,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct RecordedTrackMeta {
    pub track_id: String,
    pub user_id: String,
    pub user_name: String,
    /// `"video"` 或 `"audio"`。
    pub kind: String,
    /// `"camera"` / `"screen"` / `"rtmp"` / `"microphone"` / `"room_mix"` 等。
    pub source: String,
    /// 相对会话目录的原始轨道文件路径（如 `tracks/v_001.yhvid` 或 `tracks/a_001.wav`）。
    pub file: String,
    /// 原始容器/编码格式说明（`"yhvid-mjpeg"` / `"pcm-wav"` / `"h264-annexb"` 等）。
    pub format: String,
    pub start_ms: u64,
    pub end_ms: u64,
    #[serde(default)]
    pub width: u32,
    #[serde(default)]
    pub height: u32,
    #[serde(default)]
    pub sample_rate: u32,
    #[serde(default)]
    pub channels: u16,
    #[serde(default)]
    pub frame_count: u64,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct TimelineEvent {
    pub time_ms: u64,
    /// 事件类型：
    /// `member_join` / `member_leave` / `speaking` / `mute` /
    /// `video_start` / `video_stop` / `focus_change` / `title_change` / `track_open` / `track_close`
    pub kind: String,
    #[serde(default)]
    pub user_id: String,
    #[serde(default)]
    pub user_name: String,
    #[serde(default)]
    pub track_id: String,
    #[serde(default)]
    pub value_bool: Option<bool>,
    #[serde(default)]
    pub value_num: Option<f64>,
    #[serde(default)]
    pub value_text: String,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct MergeRequest {
    /// 指向 `session.yhrec.json` 的绝对路径。
    pub manifest_path: String,
    /// 导出目标文件路径（为空时自动在会话目录同级生成）。
    #[serde(default)]
    pub output_path: String,
    /// 容器格式：`"mp4"` | `"mkv"` | `"ts"`（mpeg-ts）。
    #[serde(default = "default_format")]
    pub format: String,
    /// 是否合并渲染到单一视频轨（默认 true；false 时写入多条独立轨道）。
    #[serde(default = "default_true")]
    pub single_track: bool,
    /// 单轨重渲染时的视频分辨率预设：`"720p"` | `"1080p"` | `"1440p"`。
    #[serde(default = "default_resolution")]
    pub resolution: String,
    /// 输出帧率（默认 30fps，范围 12..=60）。
    #[serde(default = "default_fps")]
    pub fps: u32,
}

fn default_format() -> String {
    "mp4".to_owned()
}
fn default_true() -> bool {
    true
}
fn default_resolution() -> String {
    "1080p".to_owned()
}
fn default_fps() -> u32 {
    30
}

impl MergeRequest {
    pub fn normalized_format(&self) -> &'static str {
        match self.format.trim().to_ascii_lowercase().as_str() {
            "mkv" | "matroska" => "mkv",
            "ts" | "mpeg-ts" | "mpegts" => "ts",
            _ => "mp4",
        }
    }

    pub fn target_dimensions(&self, landscape: bool) -> (u32, u32) {
        let (lw, lh) = match self.resolution.trim().to_ascii_lowercase().as_str() {
            "720p" => (1280u32, 720u32),
            "1440p" | "2k" => (2560u32, 1440u32),
            _ => (1920u32, 1080u32),
        };
        if landscape { (lw, lh) } else { (lh, lw) }
    }
}

pub fn save_manifest(path: &Path, manifest: &RecordingManifest) -> Result<(), String> {
    let text =
        serde_json::to_string_pretty(manifest).map_err(|e| format!("无法生成录制操作记录：{e}"))?;
    let tmp = path.with_extension("json.tmp");
    fs::write(&tmp, text.as_bytes()).map_err(|e| format!("写入录制操作记录失败：{e}"))?;
    if path.exists() {
        let _ = fs::remove_file(path);
    }
    fs::rename(&tmp, path).map_err(|e| format!("保存录制操作记录失败：{e}"))
}

pub fn load_manifest(path: &Path) -> Result<RecordingManifest, String> {
    let raw = fs::read_to_string(path).map_err(|e| format!("无法读取录制操作记录：{e}"))?;
    serde_json::from_str::<RecordingManifest>(&raw)
        .map_err(|e| format!("录制操作记录格式无效：{e}"))
}
