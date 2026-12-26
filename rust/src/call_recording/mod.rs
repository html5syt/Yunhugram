//! 通话分轨录制管理器：
//! 在用户选定的录制目录下建立独立会话文件夹，将动态增删的每条音频轨、视频轨分开写入原始文件，
//! 同时以统一单调毫秒时间码记录全部房间状态变化与用户头像到 `session.yhrec.json`，
//! 供通话结束后或应用设置-高级设置中事后合并与重渲染使用。
pub mod manifest;
pub mod merge_job;
pub mod merger;
pub mod mpeg1_intra;
pub mod mux_mkv;
pub mod mux_mp4;
pub mod mux_ts;
pub mod raw_tracks;
pub mod stage_renderer;
pub mod text_render;

#[cfg(test)]
mod tests;

use crate::socket::Updates;
use base64::{Engine, engine::general_purpose::STANDARD as B64};
use serde_json::{Value, json};
use std::{
    collections::HashMap,
    fs,
    path::{Path, PathBuf},
    sync::{Arc, Mutex},
    time::{Instant, SystemTime, UNIX_EPOCH},
};

use self::{
    manifest::{
        MANIFEST_VERSION, MergeRequest, RecordedParticipant, RecordedTrackMeta, RecordingManifest,
        TimelineEvent, save_manifest,
    },
    merge_job::MergeControl,
    merger::ERR_CANCELLED,
    raw_tracks::{
        CODEC_H264, CODEC_JPEG, RawVideoTrackReader, RawVideoTrackWriter, RawWavTrackWriter,
    },
    stage_renderer::{decode_png_to_rgba, encode_rgba_to_jpeg},
};

struct ActiveVideoTrack {
    meta_index: usize,
    writer: RawVideoTrackWriter,
}

struct ActiveAudioTrack {
    meta_index: usize,
    writer: RawWavTrackWriter,
}

struct ActiveSession {
    session_dir: PathBuf,
    manifest_path: PathBuf,
    started_at: Instant,
    manifest: RecordingManifest,
    video_tracks: HashMap<String, ActiveVideoTrack>,
    native_video_tracks: HashMap<String, (usize, PathBuf)>,
    audio_tracks: HashMap<String, ActiveAudioTrack>,
    next_track_seq: u32,
}

impl ActiveSession {
    fn elapsed_ms(&self) -> u64 {
        self.started_at.elapsed().as_millis() as u64
    }

    fn persist_manifest(&mut self) -> Result<(), String> {
        self.manifest.duration_ms = self.manifest.duration_ms.max(self.elapsed_ms());
        save_manifest(&self.manifest_path, &self.manifest)
    }

    fn upsert_participant(
        &mut self,
        user_id: &str,
        name: &str,
        avatar_url: &str,
        avatar_file: Option<String>,
    ) {
        if user_id.is_empty() {
            return;
        }
        if let Some(p) = self
            .manifest
            .participants
            .iter_mut()
            .find(|p| p.user_id == user_id)
        {
            if !name.is_empty() {
                p.name = name.to_owned();
            }
            if !avatar_url.is_empty() {
                p.avatar_url = avatar_url.to_owned();
            }
            if let Some(af) = avatar_file
                && !af.is_empty()
            {
                p.avatar_file = af;
            }
        } else {
            self.manifest.participants.push(RecordedParticipant {
                user_id: user_id.to_owned(),
                name: name.to_owned(),
                avatar_url: avatar_url.to_owned(),
                avatar_file: avatar_file.unwrap_or_default(),
            });
        }
    }

    fn ensure_video_track(
        &mut self,
        track_id: &str,
        user_id: &str,
        user_name: &str,
        source: &str,
        format: &str,
    ) -> Result<&mut ActiveVideoTrack, String> {
        if !self.video_tracks.contains_key(track_id) {
            let now = self.elapsed_ms();
            self.next_track_seq += 1;
            let file_name = format!(
                "v_{:03}_{}.yhvid",
                self.next_track_seq,
                sanitize_token(if user_id.is_empty() {
                    track_id
                } else {
                    user_id
                })
            );
            let rel = format!("tracks/{file_name}");
            let full = self.session_dir.join(&rel);
            let writer = RawVideoTrackWriter::create(&full, now)?;
            let meta_index = self.manifest.tracks.len();
            self.manifest.tracks.push(RecordedTrackMeta {
                track_id: track_id.to_owned(),
                user_id: user_id.to_owned(),
                user_name: user_name.to_owned(),
                kind: "video".to_owned(),
                source: if source.is_empty() {
                    "camera".to_owned()
                } else {
                    source.to_owned()
                },
                file: rel,
                format: if format.is_empty() {
                    "yhvid-mjpeg".to_owned()
                } else {
                    format.to_owned()
                },
                start_ms: now,
                end_ms: now,
                width: 0,
                height: 0,
                sample_rate: 0,
                channels: 0,
                frame_count: 0,
            });
            self.manifest.events.push(TimelineEvent {
                time_ms: now,
                kind: "video_start".to_owned(),
                user_id: user_id.to_owned(),
                user_name: user_name.to_owned(),
                track_id: track_id.to_owned(),
                value_bool: Some(true),
                value_num: None,
                value_text: source.to_owned(),
            });
            self.video_tracks
                .insert(track_id.to_owned(), ActiveVideoTrack { meta_index, writer });
            let _ = self.persist_manifest();
        }
        self.video_tracks
            .get_mut(track_id)
            .ok_or_else(|| "无法访问已打开的视频轨道".to_owned())
    }

    fn ensure_audio_track(
        &mut self,
        track_id: &str,
        user_id: &str,
        user_name: &str,
        source: &str,
        sample_rate: u32,
        channels: u16,
    ) -> Result<&mut ActiveAudioTrack, String> {
        if !self.audio_tracks.contains_key(track_id) {
            let now = self.elapsed_ms();
            let sr = sample_rate.clamp(8000, 96_000);
            let ch = channels.clamp(1, 2);
            self.next_track_seq += 1;
            let file_name = format!(
                "a_{:03}_{}.wav",
                self.next_track_seq,
                sanitize_token(if user_id.is_empty() {
                    track_id
                } else {
                    user_id
                })
            );
            let rel = format!("tracks/{file_name}");
            let full = self.session_dir.join(&rel);
            let writer = RawWavTrackWriter::create(&full, now, sr, ch)?;
            let meta_index = self.manifest.tracks.len();
            self.manifest.tracks.push(RecordedTrackMeta {
                track_id: track_id.to_owned(),
                user_id: user_id.to_owned(),
                user_name: user_name.to_owned(),
                kind: "audio".to_owned(),
                source: if source.is_empty() {
                    "room_mix".to_owned()
                } else {
                    source.to_owned()
                },
                file: rel,
                format: "pcm-wav".to_owned(),
                start_ms: now,
                end_ms: now,
                width: 0,
                height: 0,
                sample_rate: sr,
                channels: ch,
                frame_count: 0,
            });
            self.manifest.events.push(TimelineEvent {
                time_ms: now,
                kind: "track_open".to_owned(),
                user_id: user_id.to_owned(),
                user_name: user_name.to_owned(),
                track_id: track_id.to_owned(),
                value_bool: Some(true),
                value_num: None,
                value_text: "audio".to_owned(),
            });
            self.audio_tracks
                .insert(track_id.to_owned(), ActiveAudioTrack { meta_index, writer });
            let _ = self.persist_manifest();
        }
        self.audio_tracks
            .get_mut(track_id)
            .ok_or_else(|| "无法访问已打开的音频轨道".to_owned())
    }
}

pub struct CallRecordingManager {
    session: Mutex<Option<ActiveSession>>,
    active_merge: Mutex<Option<Arc<MergeControl>>>,
    updates: Option<Updates>,
}

impl CallRecordingManager {
    #[cfg(test)]
    pub fn new() -> Self {
        Self {
            session: Mutex::new(None),
            active_merge: Mutex::new(None),
            updates: None,
        }
    }

    pub fn with_updates(updates: Updates) -> Self {
        Self {
            session: Mutex::new(None),
            active_merge: Mutex::new(None),
            updates: Some(updates),
        }
    }

    pub fn start_session(
        &self,
        base_path: &str,
        title: &str,
        record_video: bool,
        landscape: bool,
    ) -> Result<Value, String> {
        let mut guard = self
            .session
            .lock()
            .map_err(|_| "录制状态锁异常".to_owned())?;
        if guard.is_some() {
            return Err("当前已有正在进行的通话录制".to_owned());
        }
        let base_dir = resolve_base_dir(base_path)?;
        let now_unix_ms = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap_or_default()
            .as_millis() as u64;
        let short_id = &uuid::Uuid::new_v4().simple().to_string()[..8];
        let session_id = format!("rec_{now_unix_ms}_{short_id}");
        let session_dir = base_dir.join(&session_id);
        fs::create_dir_all(session_dir.join("tracks"))
            .map_err(|e| format!("无法创建录制轨道目录：{e}"))?;
        fs::create_dir_all(session_dir.join("avatars"))
            .map_err(|e| format!("无法创建录制头像目录：{e}"))?;

        let manifest_path = session_dir.join("session.yhrec.json");
        let manifest = RecordingManifest {
            version: MANIFEST_VERSION,
            session_id: session_id.clone(),
            title: title.trim().to_owned(),
            record_video,
            landscape,
            started_unix_ms: now_unix_ms,
            duration_ms: 0,
            participants: Vec::new(),
            tracks: Vec::new(),
            events: vec![TimelineEvent {
                time_ms: 0,
                kind: "title_change".to_owned(),
                user_id: String::new(),
                user_name: String::new(),
                track_id: String::new(),
                value_bool: None,
                value_num: None,
                value_text: title.trim().to_owned(),
            }],
        };
        save_manifest(&manifest_path, &manifest)?;

        *guard = Some(ActiveSession {
            session_dir: session_dir.clone(),
            manifest_path: manifest_path.clone(),
            started_at: Instant::now(),
            manifest,
            video_tracks: HashMap::new(),
            native_video_tracks: HashMap::new(),
            audio_tracks: HashMap::new(),
            next_track_seq: 0,
        });

        Ok(json!({
            "recording": true,
            "sessionId": session_id,
            "sessionDir": session_dir.to_string_lossy(),
            "manifestPath": manifest_path.to_string_lossy(),
            "path": manifest_path.to_string_lossy(),
        }))
    }

    pub fn sync_room(&self, args: &Value) -> Result<Value, String> {
        let mut guard = self
            .session
            .lock()
            .map_err(|_| "录制状态锁异常".to_owned())?;
        let Some(sess) = guard.as_mut() else {
            return Ok(json!({ "ok": false }));
        };
        let now = sess.elapsed_ms();
        if let Some(title) = args["title"].as_str()
            && !title.trim().is_empty()
            && title.trim() != sess.manifest.title
        {
            sess.manifest.title = title.trim().to_owned();
            sess.manifest.events.push(TimelineEvent {
                time_ms: now,
                kind: "title_change".to_owned(),
                user_id: String::new(),
                user_name: String::new(),
                track_id: String::new(),
                value_bool: None,
                value_num: None,
                value_text: title.trim().to_owned(),
            });
        }
        if let Some(focus) = args["focusedUserId"].as_str() {
            sess.manifest.events.push(TimelineEvent {
                time_ms: now,
                kind: "focus_change".to_owned(),
                user_id: focus.to_owned(),
                user_name: String::new(),
                track_id: String::new(),
                value_bool: None,
                value_num: None,
                value_text: String::new(),
            });
        }
        if let Some(list) = args["participants"].as_array() {
            for item in list {
                let uid = item["userId"].as_str().unwrap_or("").trim();
                if uid.is_empty() {
                    continue;
                }
                let name = item["name"].as_str().unwrap_or("").trim();
                let avatar_url = item["avatarUrl"].as_str().unwrap_or("").trim();
                let existed = sess.manifest.participants.iter().any(|p| p.user_id == uid);
                sess.upsert_participant(uid, name, avatar_url, None);
                if !existed {
                    sess.manifest.events.push(TimelineEvent {
                        time_ms: now,
                        kind: "member_join".to_owned(),
                        user_id: uid.to_owned(),
                        user_name: name.to_owned(),
                        track_id: String::new(),
                        value_bool: Some(true),
                        value_num: None,
                        value_text: String::new(),
                    });
                }
            }
        }
        sess.persist_manifest()?;
        Ok(json!({ "ok": true, "timeMs": now }))
    }

    pub fn save_avatar(&self, args: &Value) -> Result<Value, String> {
        let mut guard = self
            .session
            .lock()
            .map_err(|_| "录制状态锁异常".to_owned())?;
        let Some(sess) = guard.as_mut() else {
            return Ok(json!({ "ok": false }));
        };
        let uid = args["userId"].as_str().unwrap_or("").trim();
        if uid.is_empty() {
            return Err("缺少 userId".to_owned());
        }
        let name = args["name"].as_str().unwrap_or("").trim();
        let avatar_url = args["avatarUrl"].as_str().unwrap_or("").trim();
        let jpeg_bytes = if let Some(b64) = args["jpegBase64"].as_str()
            && !b64.is_empty()
        {
            B64.decode(b64.as_bytes())
                .map_err(|e| format!("解码头像数据失败：{e}"))?
        } else if let Some(rgba_b64) = args["rgbaBase64"].as_str()
            && !rgba_b64.is_empty()
        {
            let w = args["width"].as_u64().unwrap_or(0) as u32;
            let h = args["height"].as_u64().unwrap_or(0) as u32;
            let rgba = B64
                .decode(rgba_b64.as_bytes())
                .map_err(|e| format!("解码头像像素失败：{e}"))?;
            encode_rgba_to_jpeg(&rgba, w, h, 88)?
        } else {
            return Ok(json!({ "ok": false }));
        };

        let rel = format!("avatars/{}.jpg", sanitize_token(uid));
        let full = sess.session_dir.join(&rel);
        fs::write(&full, &jpeg_bytes).map_err(|e| format!("保存头像文件失败：{e}"))?;
        sess.upsert_participant(uid, name, avatar_url, Some(rel.clone()));
        sess.persist_manifest()?;
        Ok(json!({ "ok": true, "avatarFile": rel }))
    }

    pub fn record_event(&self, args: &Value) -> Result<Value, String> {
        let mut guard = self
            .session
            .lock()
            .map_err(|_| "录制状态锁异常".to_owned())?;
        let Some(sess) = guard.as_mut() else {
            return Ok(json!({ "ok": false }));
        };
        let kind = args["kind"].as_str().unwrap_or("").trim();
        if kind.is_empty() {
            return Err("缺少事件类型".to_owned());
        }
        let now = sess.elapsed_ms();
        let uid = args["userId"].as_str().unwrap_or("").trim().to_owned();
        let uname = args["userName"].as_str().unwrap_or("").trim().to_owned();
        let tid = args["trackId"].as_str().unwrap_or("").trim().to_owned();
        if !uid.is_empty() {
            sess.upsert_participant(&uid, &uname, "", None);
        }
        sess.manifest.events.push(TimelineEvent {
            time_ms: now,
            kind: kind.to_owned(),
            user_id: uid,
            user_name: uname,
            track_id: tid,
            value_bool: args["valueBool"].as_bool(),
            value_num: args["valueNum"].as_f64(),
            value_text: args["valueText"].as_str().unwrap_or("").to_owned(),
        });
        sess.manifest.duration_ms = sess.manifest.duration_ms.max(now);
        Ok(json!({ "ok": true, "timeMs": now }))
    }

    pub fn push_track_audio(&self, args: &Value) -> Result<Value, String> {
        let mut guard = self
            .session
            .lock()
            .map_err(|_| "录制状态锁异常".to_owned())?;
        let Some(sess) = guard.as_mut() else {
            return Ok(json!({ "ok": false }));
        };
        let b64 = args["pcmBase64"].as_str().unwrap_or("");
        if b64.is_empty() {
            return Ok(json!({ "ok": false }));
        }
        let bytes = B64
            .decode(b64.as_bytes())
            .map_err(|e| format!("解码音频数据失败：{e}"))?;
        if bytes.len() < 2 {
            return Ok(json!({ "ok": false }));
        }
        let mut samples = Vec::with_capacity(bytes.len() / 2);
        for chunk in bytes.as_chunks::<2>().0 {
            samples.push(i16::from_le_bytes([chunk[0], chunk[1]]));
        }
        let track_id = args["trackId"].as_str().unwrap_or("room_audio").trim();
        let user_id = args["userId"].as_str().unwrap_or("").trim();
        let user_name = args["userName"].as_str().unwrap_or("").trim();
        let source = args["source"].as_str().unwrap_or("room_mix").trim();
        let sr = args["sampleRate"].as_u64().unwrap_or(48_000) as u32;
        let ch = args["channels"].as_u64().unwrap_or(2) as u16;
        let now = sess.elapsed_ms();

        let track = sess.ensure_audio_track(track_id, user_id, user_name, source, sr, ch)?;
        track.writer.push_pcm(&samples, now)?;
        let meta_idx = track.meta_index;
        let last_ms = track.writer.last_ms;
        if let Some(meta) = sess.manifest.tracks.get_mut(meta_idx) {
            meta.end_ms = meta.end_ms.max(last_ms);
            meta.frame_count += 1;
        }
        sess.manifest.duration_ms = sess.manifest.duration_ms.max(last_ms);
        Ok(json!({ "ok": true, "timeMs": now }))
    }

    pub fn push_track_video(&self, args: &Value) -> Result<Value, String> {
        let mut guard = self
            .session
            .lock()
            .map_err(|_| "录制状态锁异常".to_owned())?;
        let Some(sess) = guard.as_mut() else {
            return Ok(json!({ "ok": false }));
        };
        if !sess.manifest.record_video {
            return Ok(json!({ "ok": false }));
        }
        let track_id = args["trackId"].as_str().unwrap_or("stage_video").trim();
        let user_id = args["userId"].as_str().unwrap_or("").trim();
        let user_name = args["userName"].as_str().unwrap_or("").trim();
        let source = args["source"].as_str().unwrap_or("camera").trim();
        let w = args["width"].as_u64().unwrap_or(0) as u32;
        let h = args["height"].as_u64().unwrap_or(0) as u32;
        let now = sess.elapsed_ms();

        if let Some(jpeg_b64) = args["jpegBase64"].as_str()
            && !jpeg_b64.is_empty()
        {
            let payload = B64
                .decode(jpeg_b64.as_bytes())
                .map_err(|e| format!("解码视频帧失败：{e}"))?;
            let track =
                sess.ensure_video_track(track_id, user_id, user_name, source, "yhvid-mjpeg")?;
            track.writer.push_encoded(now, w, h, CODEC_JPEG, &payload)?;
            let meta_idx = track.meta_index;
            let (fw, fh, fc) = (
                track.writer.width,
                track.writer.height,
                track.writer.frame_count,
            );
            if let Some(meta) = sess.manifest.tracks.get_mut(meta_idx) {
                meta.end_ms = meta.end_ms.max(now);
                meta.width = meta.width.max(fw);
                meta.height = meta.height.max(fh);
                meta.frame_count = fc;
            }
            sess.manifest.duration_ms = sess.manifest.duration_ms.max(now);
            return Ok(json!({ "ok": true, "timeMs": now }));
        }

        if let Some(h264_b64) = args["h264Base64"].as_str()
            && !h264_b64.is_empty()
        {
            let payload = B64
                .decode(h264_b64.as_bytes())
                .map_err(|e| format!("解码 H.264 帧失败：{e}"))?;
            let track =
                sess.ensure_video_track(track_id, user_id, user_name, source, "h264-annexb")?;
            track.writer.push_encoded(now, w, h, CODEC_H264, &payload)?;
            let meta_idx = track.meta_index;
            let (fw, fh, fc) = (
                track.writer.width,
                track.writer.height,
                track.writer.frame_count,
            );
            if let Some(meta) = sess.manifest.tracks.get_mut(meta_idx) {
                meta.end_ms = meta.end_ms.max(now);
                meta.width = meta.width.max(fw);
                meta.height = meta.height.max(fh);
                meta.frame_count = fc;
            }
            sess.manifest.duration_ms = sess.manifest.duration_ms.max(now);
            return Ok(json!({ "ok": true, "timeMs": now }));
        }

        if let Some(png_b64) = args["pngBase64"].as_str()
            && !png_b64.is_empty()
        {
            let png_bytes = B64
                .decode(png_b64.as_bytes())
                .map_err(|e| format!("解码 PNG 视频帧失败：{e}"))?;
            if let Some(img) = decode_png_to_rgba(&png_bytes) {
                let track =
                    sess.ensure_video_track(track_id, user_id, user_name, source, "yhvid-mjpeg")?;
                track
                    .writer
                    .push_rgba(now, img.width as u32, img.height as u32, &img.rgba)?;
                let meta_idx = track.meta_index;
                let (fw, fh, fc) = (
                    track.writer.width,
                    track.writer.height,
                    track.writer.frame_count,
                );
                if let Some(meta) = sess.manifest.tracks.get_mut(meta_idx) {
                    meta.end_ms = meta.end_ms.max(now);
                    meta.width = meta.width.max(fw);
                    meta.height = meta.height.max(fh);
                    meta.frame_count = fc;
                }
                sess.manifest.duration_ms = sess.manifest.duration_ms.max(now);
                return Ok(json!({ "ok": true, "timeMs": now }));
            }
            return Ok(json!({ "ok": false }));
        }

        if let Some(rgba_b64) = args["rgbaBase64"].as_str()
            && !rgba_b64.is_empty()
        {
            let rgba = B64
                .decode(rgba_b64.as_bytes())
                .map_err(|e| format!("解码像素帧失败：{e}"))?;
            let track =
                sess.ensure_video_track(track_id, user_id, user_name, source, "yhvid-mjpeg")?;
            track.writer.push_rgba(now, w, h, &rgba)?;
            let meta_idx = track.meta_index;
            let (fw, fh, fc) = (
                track.writer.width,
                track.writer.height,
                track.writer.frame_count,
            );
            if let Some(meta) = sess.manifest.tracks.get_mut(meta_idx) {
                meta.end_ms = meta.end_ms.max(now);
                meta.width = meta.width.max(fw);
                meta.height = meta.height.max(fh);
                meta.frame_count = fc;
            }
            sess.manifest.duration_ms = sess.manifest.duration_ms.max(now);
            return Ok(json!({ "ok": true, "timeMs": now }));
        }

        Ok(json!({ "ok": false }))
    }

    /// 为 Windows 原生高帧率（50–60fps）直写录制器分配 `.yhvid` 轨道路径并登记时间线事件。
    pub fn open_native_video_track(&self, args: &Value) -> Result<Value, String> {
        let mut guard = self
            .session
            .lock()
            .map_err(|_| "录制状态锁异常".to_owned())?;
        let Some(sess) = guard.as_mut() else {
            return Ok(json!({ "ok": false }));
        };
        if !sess.manifest.record_video {
            return Ok(json!({ "ok": false }));
        }
        let track_id = args["trackId"].as_str().unwrap_or("").trim();
        if track_id.is_empty() {
            return Err("缺少 trackId".to_owned());
        }
        if let Some((_, existing_path)) = sess.native_video_tracks.get(track_id) {
            return Ok(json!({
                "ok": true,
                "trackId": track_id,
                "filePath": existing_path.to_string_lossy(),
                "startMs": sess.elapsed_ms(),
            }));
        }
        let user_id = args["userId"].as_str().unwrap_or("").trim();
        let user_name = args["userName"].as_str().unwrap_or("").trim();
        let source = args["source"].as_str().unwrap_or("camera").trim();
        let now = sess.elapsed_ms();
        sess.next_track_seq += 1;
        let file_name = format!(
            "v_{:03}_{}.yhvid",
            sess.next_track_seq,
            sanitize_token(if user_id.is_empty() {
                track_id
            } else {
                user_id
            })
        );
        let rel = format!("tracks/{file_name}");
        let full = sess.session_dir.join(&rel);
        let meta_index = sess.manifest.tracks.len();
        sess.manifest.tracks.push(RecordedTrackMeta {
            track_id: track_id.to_owned(),
            user_id: user_id.to_owned(),
            user_name: user_name.to_owned(),
            kind: "video".to_owned(),
            source: if source.is_empty() {
                "camera".to_owned()
            } else {
                source.to_owned()
            },
            file: rel,
            format: "yhvid-mjpeg".to_owned(),
            start_ms: now,
            end_ms: now,
            width: 0,
            height: 0,
            sample_rate: 0,
            channels: 0,
            frame_count: 0,
        });
        sess.manifest.events.push(TimelineEvent {
            time_ms: now,
            kind: "video_start".to_owned(),
            user_id: user_id.to_owned(),
            user_name: user_name.to_owned(),
            track_id: track_id.to_owned(),
            value_bool: Some(true),
            value_num: None,
            value_text: source.to_owned(),
        });
        sess.native_video_tracks
            .insert(track_id.to_owned(), (meta_index, full.clone()));
        sess.persist_manifest()?;
        Ok(json!({
            "ok": true,
            "trackId": track_id,
            "filePath": full.to_string_lossy(),
            "startMs": now,
        }))
    }

    /// 关闭由原生高帧率直写器录制的视频轨并回填帧数、分辨率与结束时间码。
    pub fn close_native_video_track(&self, args: &Value) -> Result<Value, String> {
        let mut guard = self
            .session
            .lock()
            .map_err(|_| "录制状态锁异常".to_owned())?;
        let Some(sess) = guard.as_mut() else {
            return Ok(json!({ "ok": false }));
        };
        let tid = args["trackId"].as_str().unwrap_or("").trim();
        let Some((meta_index, full_path)) = sess.native_video_tracks.remove(tid) else {
            return Ok(json!({ "ok": false }));
        };
        let now = sess.elapsed_ms();
        let mut fc = args["frameCount"].as_u64().unwrap_or(0);
        let mut last_ms = args["lastMs"].as_u64().unwrap_or(0);
        let mut w = args["width"].as_u64().unwrap_or(0) as u32;
        let mut h = args["height"].as_u64().unwrap_or(0) as u32;
        if fc == 0
            && let Ok(reader) = RawVideoTrackReader::open(&full_path)
            && !reader.frames.is_empty()
        {
            fc = reader.frames.len() as u64;
            if let Some(last) = reader.frames.last() {
                last_ms = last_ms.max(last.pts_ms);
                w = w.max(last.width);
                h = h.max(last.height);
            }
        }
        let mut uid = String::new();
        let mut uname = String::new();
        if let Some(meta) = sess.manifest.tracks.get_mut(meta_index) {
            meta.end_ms = meta.end_ms.max(last_ms.max(now));
            meta.width = meta.width.max(w);
            meta.height = meta.height.max(h);
            meta.frame_count = fc;
            uid = meta.user_id.clone();
            uname = meta.user_name.clone();
        }
        sess.manifest.duration_ms = sess.manifest.duration_ms.max(last_ms.max(now));
        sess.manifest.events.push(TimelineEvent {
            time_ms: now,
            kind: "video_stop".to_owned(),
            user_id: uid,
            user_name: uname,
            track_id: tid.to_owned(),
            value_bool: Some(false),
            value_num: None,
            value_text: String::new(),
        });
        sess.persist_manifest()?;
        Ok(json!({ "ok": true, "timeMs": now, "frameCount": fc }))
    }

    pub fn close_track(&self, track_id: &str, kind: &str) -> Result<Value, String> {
        let mut guard = self
            .session
            .lock()
            .map_err(|_| "录制状态锁异常".to_owned())?;
        let Some(sess) = guard.as_mut() else {
            return Ok(json!({ "ok": false }));
        };
        let now = sess.elapsed_ms();
        let tid = track_id.trim();
        if (kind.is_empty() || kind == "video")
            && let Some(vt) = sess.video_tracks.remove(tid)
        {
            let (fc, last_ms, w, h) = vt.writer.finalize()?;
            let mut uid = String::new();
            let mut uname = String::new();
            if let Some(meta) = sess.manifest.tracks.get_mut(vt.meta_index) {
                meta.end_ms = meta.end_ms.max(last_ms.max(now));
                meta.width = meta.width.max(w);
                meta.height = meta.height.max(h);
                meta.frame_count = fc;
                uid = meta.user_id.clone();
                uname = meta.user_name.clone();
            }
            sess.manifest.events.push(TimelineEvent {
                time_ms: now,
                kind: "video_stop".to_owned(),
                user_id: uid,
                user_name: uname,
                track_id: tid.to_owned(),
                value_bool: Some(false),
                value_num: None,
                value_text: String::new(),
            });
            sess.persist_manifest()?;
            return Ok(json!({ "ok": true, "timeMs": now }));
        }
        if (kind.is_empty() || kind == "audio")
            && let Some(at) = sess.audio_tracks.remove(tid)
        {
            let (_, last_ms) = at.writer.finalize()?;
            let mut uid = String::new();
            let mut uname = String::new();
            if let Some(meta) = sess.manifest.tracks.get_mut(at.meta_index) {
                meta.end_ms = meta.end_ms.max(last_ms.max(now));
                uid = meta.user_id.clone();
                uname = meta.user_name.clone();
            }
            sess.manifest.events.push(TimelineEvent {
                time_ms: now,
                kind: "track_close".to_owned(),
                user_id: uid,
                user_name: uname,
                track_id: tid.to_owned(),
                value_bool: Some(false),
                value_num: None,
                value_text: "audio".to_owned(),
            });
            sess.persist_manifest()?;
            return Ok(json!({ "ok": true, "timeMs": now }));
        }
        Ok(json!({ "ok": false }))
    }

    pub fn stop_session(&self) -> Result<Value, String> {
        let mut guard = self
            .session
            .lock()
            .map_err(|_| "录制状态锁异常".to_owned())?;
        let Some(mut sess) = guard.take() else {
            return Ok(json!({ "recording": false }));
        };
        let end_ms = sess.elapsed_ms();
        for (_, vt) in sess.video_tracks.drain() {
            if let Ok((fc, last_ms, w, h)) = vt.writer.finalize()
                && let Some(meta) = sess.manifest.tracks.get_mut(vt.meta_index)
            {
                meta.end_ms = meta.end_ms.max(last_ms.max(end_ms));
                meta.width = meta.width.max(w);
                meta.height = meta.height.max(h);
                meta.frame_count = fc;
            }
        }
        for (_, (meta_index, full_path)) in sess.native_video_tracks.drain() {
            let mut fc = 0u64;
            let mut last_ms = end_ms;
            let mut w = 0u32;
            let mut h = 0u32;
            if let Ok(reader) = RawVideoTrackReader::open(&full_path)
                && !reader.frames.is_empty()
            {
                fc = reader.frames.len() as u64;
                if let Some(last) = reader.frames.last() {
                    last_ms = last_ms.max(last.pts_ms);
                    w = last.width;
                    h = last.height;
                }
            }
            if let Some(meta) = sess.manifest.tracks.get_mut(meta_index) {
                meta.end_ms = meta.end_ms.max(last_ms);
                meta.width = meta.width.max(w);
                meta.height = meta.height.max(h);
                if fc > 0 {
                    meta.frame_count = fc;
                }
            }
        }
        for (_, at) in sess.audio_tracks.drain() {
            if let Ok((_, last_ms)) = at.writer.finalize()
                && let Some(meta) = sess.manifest.tracks.get_mut(at.meta_index)
            {
                meta.end_ms = meta.end_ms.max(last_ms.max(end_ms));
            }
        }
        sess.manifest.duration_ms = sess.manifest.duration_ms.max(end_ms);
        save_manifest(&sess.manifest_path, &sess.manifest)?;

        let video_count = sess
            .manifest
            .tracks
            .iter()
            .filter(|t| t.kind == "video")
            .count();
        let audio_count = sess
            .manifest
            .tracks
            .iter()
            .filter(|t| t.kind == "audio")
            .count();
        Ok(json!({
            "recording": false,
            "sessionId": sess.manifest.session_id,
            "sessionDir": sess.session_dir.to_string_lossy(),
            "manifestPath": sess.manifest_path.to_string_lossy(),
            "path": sess.manifest_path.to_string_lossy(),
            "durationMs": sess.manifest.duration_ms,
            "videoTrackCount": video_count,
            "audioTrackCount": audio_count,
            "eventCount": sess.manifest.events.len(),
        }))
    }

    /// 保存已下载的头像原始字节到 `avatars/`：若为 JPEG 直接写入 `.jpg`，
    /// 若为 PNG/WebP 等格式则同步保存原件并告知上层转码为 `.jpg` 供单轨重渲染使用。
    pub fn save_avatar_bytes(
        &self,
        user_id: &str,
        name: &str,
        avatar_url: &str,
        bytes: &[u8],
    ) -> Result<Value, String> {
        let mut guard = self
            .session
            .lock()
            .map_err(|_| "录制状态锁异常".to_owned())?;
        let Some(sess) = guard.as_mut() else {
            return Ok(json!({ "ok": false }));
        };
        if user_id.trim().is_empty() || bytes.len() < 16 {
            return Ok(json!({ "ok": false }));
        }
        let is_jpeg = bytes[0] == 0xff && bytes[1] == 0xd8;
        let is_png =
            bytes.len() >= 8 && bytes[0..8] == [0x89, b'P', b'N', b'G', 0x0d, 0x0a, 0x1a, 0x0a];
        let ext = if is_jpeg {
            "jpg"
        } else if is_png {
            "png"
        } else {
            "img"
        };
        let rel = format!("avatars/{}.{ext}", sanitize_token(user_id.trim()));
        let full = sess.session_dir.join(&rel);
        fs::write(&full, bytes).map_err(|e| format!("保存头像文件失败：{e}"))?;
        sess.upsert_participant(
            user_id.trim(),
            name.trim(),
            avatar_url.trim(),
            Some(rel.clone()),
        );
        sess.persist_manifest()?;
        Ok(json!({
            "ok": true,
            "avatarFile": rel,
            "isJpeg": is_jpeg,
            "isSupported": is_jpeg || is_png,
        }))
    }

    pub fn has_cached_jpeg_avatar(&self, user_id: &str) -> bool {
        let Ok(guard) = self.session.lock() else {
            return false;
        };
        let Some(sess) = guard.as_ref() else {
            return false;
        };
        sess.manifest.participants.iter().any(|p| {
            p.user_id == user_id
                && (p.avatar_file.ends_with(".jpg") || p.avatar_file.ends_with(".png"))
                && sess.session_dir.join(&p.avatar_file).exists()
        })
    }

    pub fn inspect_manifest(&self, manifest_path: &str) -> Result<Value, String> {
        merger::inspect_manifest(manifest_path)
    }

    pub fn merge_recording(&self, args: &Value) -> Result<Value, String> {
        let req: MergeRequest =
            serde_json::from_value(args.clone()).map_err(|e| format!("合并参数格式错误：{e}"))?;
        merger::merge_recording(&req)
    }

    /// 启动后台异步流式合并任务，立即返回任务编号与初始进度，避免阻塞主循环或超时。
    pub fn start_merge_job(&self, args: &Value, generation: u64) -> Result<Value, String> {
        let req: MergeRequest =
            serde_json::from_value(args.clone()).map_err(|e| format!("合并参数格式错误：{e}"))?;
        let mut active = self
            .active_merge
            .lock()
            .map_err(|_| "合并状态锁异常".to_owned())?;
        if let Some(prev) = active.as_ref()
            && !prev.is_terminal()
        {
            return Err("当前已有正在进行的合并任务，请先等待完成或取消".to_owned());
        }
        let job_id = format!("merge_{}", &uuid::Uuid::new_v4().simple().to_string()[..10]);
        let ctrl = MergeControl::new(
            generation,
            job_id,
            req.manifest_path.trim().to_owned(),
            req.normalized_format().to_owned(),
            req.single_track,
            self.updates.clone(),
        );
        let initial = ctrl.snapshot().to_json();
        *active = Some(ctrl.clone());
        drop(active);

        ctrl.emit_now();
        let worker_ctrl = ctrl.clone();
        std::thread::Builder::new()
            .name("yh-rec-merge".to_owned())
            .spawn(
                move || match merger::merge_recording_with_control(&req, Some(&worker_ctrl)) {
                    Ok(val) => {
                        let out = val["outputPath"].as_str().unwrap_or("").to_owned();
                        let dur = val["durationMs"].as_u64().unwrap_or(0);
                        let frames = val["totalFrames"].as_u64().unwrap_or(1);
                        worker_ctrl.mark_completed(out, dur, frames);
                    }
                    Err(err) if err == ERR_CANCELLED => {
                        worker_ctrl.mark_cancelled();
                    }
                    Err(err) => {
                        worker_ctrl.mark_failed(err);
                    }
                },
            )
            .map_err(|e| format!("无法启动后台合并线程：{e}"))?;

        Ok(initial)
    }

    pub fn merge_job_status(&self) -> Value {
        let Ok(active) = self.active_merge.lock() else {
            return json!({ "active": false, "state": "idle" });
        };
        match active.as_ref() {
            Some(ctrl) => ctrl.snapshot().to_json(),
            None => json!({ "active": false, "state": "idle" }),
        }
    }

    pub fn pause_merge_job(&self) -> Result<Value, String> {
        let active = self
            .active_merge
            .lock()
            .map_err(|_| "合并状态锁异常".to_owned())?;
        if let Some(ctrl) = active.as_ref() {
            ctrl.pause();
            return Ok(ctrl.snapshot().to_json());
        }
        Ok(json!({ "active": false, "state": "idle" }))
    }

    pub fn resume_merge_job(&self) -> Result<Value, String> {
        let active = self
            .active_merge
            .lock()
            .map_err(|_| "合并状态锁异常".to_owned())?;
        if let Some(ctrl) = active.as_ref() {
            ctrl.resume();
            return Ok(ctrl.snapshot().to_json());
        }
        Ok(json!({ "active": false, "state": "idle" }))
    }

    pub fn cancel_merge_job(&self) -> Result<Value, String> {
        let active = self
            .active_merge
            .lock()
            .map_err(|_| "合并状态锁异常".to_owned())?;
        if let Some(ctrl) = active.as_ref() {
            ctrl.cancel();
            return Ok(ctrl.snapshot().to_json());
        }
        Ok(json!({ "active": false, "state": "idle" }))
    }
}

fn resolve_base_dir(raw: &str) -> Result<PathBuf, String> {
    let trimmed = raw.trim();
    if trimmed.is_empty() {
        return Err("请先指定录制保存位置".to_owned());
    }
    let p = Path::new(trimmed);
    let dir = if p.extension().is_some() && !p.is_dir() {
        p.parent().unwrap_or(Path::new(".")).to_path_buf()
    } else {
        p.to_path_buf()
    };
    fs::create_dir_all(&dir).map_err(|e| format!("无法创建录制保存目录：{e}"))?;
    Ok(dir)
}

fn sanitize_token(raw: &str) -> String {
    let mut out = String::with_capacity(raw.len().min(24));
    for c in raw.chars().take(24) {
        if c.is_ascii_alphanumeric() || c == '_' || c == '-' {
            out.push(c);
        } else {
            out.push('_');
        }
    }
    if out.is_empty() {
        "track".to_owned()
    } else {
        out
    }
}
