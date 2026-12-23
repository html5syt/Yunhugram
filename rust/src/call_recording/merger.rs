//! 通话分轨录制的事后合并与重渲染引擎。
//! 支持：
//! 1. 单轨重渲染模式：读取统一时间码的操作记录文件与头像，按指定分辨率（720p/1080p/1440p）
//!    重绘整个视频通话窗口画面并混音，输出为 MP4 / MKV / MPEG-TS；
//! 2. 多轨保留模式：保留全部独立音视频轨，其中 MPEG-TS 按时间轴动态增删 PMT 活跃轨道，
//!    MKV / MP4 对无画面时段填充对应用户占位帧、对无声时段填充静音以严格对齐时间码；
//! 3. 绝不删除任何原始录制文件与操作记录文件。
use serde_json::{Value, json};
use std::{
    collections::HashMap,
    fs,
    path::{Path, PathBuf},
};

use super::{
    manifest::{MergeRequest, RecordedTrackMeta, RecordingManifest, load_manifest},
    mux_mkv::{MkvBlock, MkvTrackDef, MkvWriter},
    mux_mp4::MultiTrackMp4Writer,
    mux_ts::{
        DynamicMpegTsWriter, TS_STREAM_H264, TS_STREAM_LPCM, TS_STREAM_MJPEG, TsElementaryStream,
    },
    raw_tracks::{
        CODEC_H264, RawVideoTrackReader, align_single_audio_track, mix_audio_tracks_aligned,
        read_wav_as_48k_stereo,
    },
    stage_renderer::{
        DecodedImage, RoomTimelineState, decode_jpeg_to_rgba, encode_rgba_to_jpeg,
        load_avatars_map, render_placeholder_frame, render_stage_frame,
    },
};

const AUDIO_SR: u32 = 48_000;
const AUDIO_CH: u16 = 2;

/// 读取并返回 `session.yhrec.json` 的概览信息，供界面展示。
pub fn inspect_manifest(manifest_path: &str) -> Result<Value, String> {
    let path = Path::new(manifest_path.trim());
    let manifest = load_manifest(path)?;
    let base_dir = path
        .parent()
        .map(Path::to_path_buf)
        .unwrap_or_else(|| PathBuf::from("."));
    let video_tracks: Vec<&RecordedTrackMeta> = manifest
        .tracks
        .iter()
        .filter(|t| t.kind == "video")
        .collect();
    let audio_tracks: Vec<&RecordedTrackMeta> = manifest
        .tracks
        .iter()
        .filter(|t| t.kind == "audio")
        .collect();
    Ok(json!({
        "manifestPath": path.to_string_lossy(),
        "sessionDir": base_dir.to_string_lossy(),
        "sessionId": manifest.session_id,
        "title": manifest.title,
        "recordVideo": manifest.record_video,
        "landscape": manifest.landscape,
        "startedUnixMs": manifest.started_unix_ms,
        "durationMs": manifest.duration_ms,
        "participantCount": manifest.participants.len(),
        "videoTrackCount": video_tracks.len(),
        "audioTrackCount": audio_tracks.len(),
        "eventCount": manifest.events.len(),
        "participants": manifest.participants.iter().map(|p| json!({
            "userId": p.user_id,
            "name": p.name,
            "hasAvatar": !p.avatar_file.is_empty(),
        })).collect::<Vec<_>>(),
    }))
}

/// 按合并参数执行离线合成或分轨封装，全过程不改动、不删除任何原始录制文件。
pub fn merge_recording(req: &MergeRequest) -> Result<Value, String> {
    let manifest_path = Path::new(req.manifest_path.trim());
    let manifest = load_manifest(manifest_path)?;
    let base_dir = manifest_path
        .parent()
        .ok_or_else(|| "无法定位录制会话目录".to_owned())?;

    let fmt = req.normalized_format();
    let fps = req.fps.clamp(12, 30);
    let duration_ms = resolve_duration_ms(&manifest);
    let output_path = resolve_output_path(req, base_dir, &manifest, fmt)?;
    if let Some(parent) = output_path.parent() {
        fs::create_dir_all(parent).map_err(|e| format!("无法创建输出目录：{e}"))?;
    }

    let avatars = load_avatars_map(base_dir, &manifest);
    let video_metas: Vec<RecordedTrackMeta> = manifest
        .tracks
        .iter()
        .filter(|t| t.kind == "video")
        .cloned()
        .collect();
    let audio_metas: Vec<RecordedTrackMeta> = manifest
        .tracks
        .iter()
        .filter(|t| t.kind == "audio")
        .cloned()
        .collect();

    if req.single_track {
        let (w, h) = req.target_dimensions(manifest.landscape);
        merge_single_track(
            base_dir,
            &manifest,
            &video_metas,
            &audio_metas,
            &avatars,
            &output_path,
            fmt,
            w,
            h,
            fps,
            duration_ms,
        )?;
        Ok(json!({
            "outputPath": output_path.to_string_lossy(),
            "format": fmt,
            "singleTrack": true,
            "width": w,
            "height": h,
            "fps": fps,
            "durationMs": duration_ms,
            "videoTrackCount": 1,
            "audioTrackCount": if audio_metas.is_empty() { 0 } else { 1 },
            "rawPreserved": true,
        }))
    } else {
        let (v_count, a_count) = merge_multi_track(
            base_dir,
            &manifest,
            &video_metas,
            &audio_metas,
            &avatars,
            &output_path,
            fmt,
            fps,
            duration_ms,
        )?;
        Ok(json!({
            "outputPath": output_path.to_string_lossy(),
            "format": fmt,
            "singleTrack": false,
            "width": 0,
            "height": 0,
            "fps": fps,
            "durationMs": duration_ms,
            "videoTrackCount": v_count,
            "audioTrackCount": a_count,
            "rawPreserved": true,
        }))
    }
}

fn resolve_duration_ms(manifest: &RecordingManifest) -> u64 {
    let mut dur = manifest.duration_ms;
    for t in &manifest.tracks {
        dur = dur.max(t.end_ms);
    }
    for e in &manifest.events {
        dur = dur.max(e.time_ms);
    }
    dur.max(500)
}

fn resolve_output_path(
    req: &MergeRequest,
    base_dir: &Path,
    manifest: &RecordingManifest,
    fmt: &str,
) -> Result<PathBuf, String> {
    if !req.output_path.trim().is_empty() {
        return Ok(PathBuf::from(req.output_path.trim()));
    }
    let parent = base_dir.parent().unwrap_or(base_dir);
    let mode_tag = if req.single_track {
        format!("single_{}", req.resolution.trim().to_ascii_lowercase())
    } else {
        "multitrack".to_owned()
    };
    let stem = if manifest.session_id.is_empty() {
        "call_recording"
    } else {
        manifest.session_id.as_str()
    };
    Ok(parent.join(format!("{stem}_{mode_tag}.{fmt}")))
}

fn load_audio_segments(
    base_dir: &Path,
    audio_metas: &[RecordedTrackMeta],
) -> Vec<(RecordedTrackMeta, Vec<i16>)> {
    let mut out = Vec::new();
    for meta in audio_metas {
        let p = base_dir.join(&meta.file);
        if let Ok(pcm) = read_wav_as_48k_stereo(&p)
            && !pcm.is_empty()
        {
            out.push((meta.clone(), pcm));
        }
    }
    out
}

fn pcm_slice_for_window(pcm: &[i16], start_ms: u64, end_ms: u64) -> &[i16] {
    let ch = AUDIO_CH as usize;
    let s_frame = ((start_ms * AUDIO_SR as u64) / 1000) as usize;
    let e_frame = ((end_ms * AUDIO_SR as u64) / 1000) as usize;
    let s_idx = (s_frame * ch).min(pcm.len());
    let e_idx = (e_frame * ch).min(pcm.len());
    if e_idx <= s_idx {
        &[]
    } else {
        &pcm[s_idx..e_idx]
    }
}

fn pcm_to_le_bytes(pcm: &[i16]) -> Vec<u8> {
    let mut out = Vec::with_capacity(pcm.len() * 2);
    for &s in pcm {
        out.extend_from_slice(&s.to_le_bytes());
    }
    out
}

#[allow(clippy::too_many_arguments)]
fn merge_single_track(
    base_dir: &Path,
    manifest: &RecordingManifest,
    video_metas: &[RecordedTrackMeta],
    audio_metas: &[RecordedTrackMeta],
    avatars: &HashMap<String, DecodedImage>,
    output_path: &Path,
    fmt: &str,
    width: u32,
    height: u32,
    fps: u32,
    duration_ms: u64,
) -> Result<(), String> {
    let mut readers: HashMap<String, RawVideoTrackReader> = HashMap::new();
    for meta in video_metas {
        let p = base_dir.join(&meta.file);
        if let Ok(r) = RawVideoTrackReader::open(&p) {
            readers.insert(meta.track_id.clone(), r);
        }
    }

    let audio_loaded = load_audio_segments(base_dir, audio_metas);
    let mixed_audio: Vec<i16> = if audio_loaded.is_empty() {
        Vec::new()
    } else {
        let segs: Vec<(u64, Vec<i16>)> = audio_loaded
            .iter()
            .map(|(m, pcm)| (m.start_ms, pcm.clone()))
            .collect();
        mix_audio_tracks_aligned(duration_ms, &segs)
    };
    let has_audio = !mixed_audio.is_empty();

    let total_frames = ((duration_ms * fps as u64) / 1000).max(1);
    let mut decode_cache: HashMap<String, (u64, DecodedImage)> = HashMap::new();

    match fmt {
        "mkv" => {
            let mut defs = vec![MkvTrackDef {
                number: 1,
                name: "通话主画面".to_owned(),
                is_video: true,
                width,
                height,
                sample_rate: 0,
                channels: 0,
            }];
            if has_audio {
                defs.push(MkvTrackDef {
                    number: 2,
                    name: "通话混音".to_owned(),
                    is_video: false,
                    width: 0,
                    height: 0,
                    sample_rate: AUDIO_SR,
                    channels: AUDIO_CH,
                });
            }
            let mut writer = MkvWriter::create(output_path, duration_ms, &defs)?;
            for idx in 0..total_frames {
                let t_ms = idx * 1000 / fps as u64;
                let next_ms = (idx + 1) * 1000 / fps as u64;
                let jpeg = render_single_stage_jpeg(
                    manifest,
                    &mut readers,
                    &mut decode_cache,
                    avatars,
                    width,
                    height,
                    t_ms,
                )?;
                writer.push_block(&MkvBlock {
                    track_number: 1,
                    pts_ms: t_ms,
                    keyframe: true,
                    data: jpeg,
                })?;
                if has_audio {
                    let slice = pcm_slice_for_window(&mixed_audio, t_ms, next_ms);
                    if !slice.is_empty() {
                        writer.push_block(&MkvBlock {
                            track_number: 2,
                            pts_ms: t_ms,
                            keyframe: true,
                            data: pcm_to_le_bytes(slice),
                        })?;
                    }
                }
            }
            writer.finalize()
        }
        "ts" => {
            let mut writer = DynamicMpegTsWriter::create(output_path)?;
            let mut streams = vec![TsElementaryStream {
                pid: 0x0101,
                stream_type: TS_STREAM_MJPEG,
                stream_id: 0xe0,
                descriptor_tag: *b"MJPG",
            }];
            if has_audio {
                streams.push(TsElementaryStream {
                    pid: 0x0201,
                    stream_type: TS_STREAM_LPCM,
                    stream_id: 0xbd,
                    descriptor_tag: *b"LPCM",
                });
            }
            writer.set_active_streams(streams)?;
            for idx in 0..total_frames {
                let t_ms = idx * 1000 / fps as u64;
                let next_ms = (idx + 1) * 1000 / fps as u64;
                let jpeg = render_single_stage_jpeg(
                    manifest,
                    &mut readers,
                    &mut decode_cache,
                    avatars,
                    width,
                    height,
                    t_ms,
                )?;
                writer.push_pes(0x0101, 0xe0, t_ms, &jpeg)?;
                if has_audio {
                    let slice = pcm_slice_for_window(&mixed_audio, t_ms, next_ms);
                    if !slice.is_empty() {
                        writer.push_pes(0x0201, 0xbd, t_ms, &pcm_to_le_bytes(slice))?;
                    }
                }
            }
            writer.finalize()
        }
        _ => {
            let mut writer = MultiTrackMp4Writer::create(output_path)?;
            let v_idx = writer.add_video_track("通话主画面".to_owned(), width, height, fps);
            let a_idx = if has_audio {
                Some(writer.add_audio_track("通话混音".to_owned(), AUDIO_SR, AUDIO_CH))
            } else {
                None
            };
            for idx in 0..total_frames {
                let t_ms = idx * 1000 / fps as u64;
                let next_ms = (idx + 1) * 1000 / fps as u64;
                let jpeg = render_single_stage_jpeg(
                    manifest,
                    &mut readers,
                    &mut decode_cache,
                    avatars,
                    width,
                    height,
                    t_ms,
                )?;
                writer.push_video_jpeg(v_idx, &jpeg)?;
                if let Some(ai) = a_idx {
                    let slice = pcm_slice_for_window(&mixed_audio, t_ms, next_ms);
                    if !slice.is_empty() {
                        writer.push_audio_pcm(ai, slice)?;
                    }
                }
            }
            writer.finalize()
        }
    }
}

fn render_single_stage_jpeg(
    manifest: &RecordingManifest,
    readers: &mut HashMap<String, RawVideoTrackReader>,
    decode_cache: &mut HashMap<String, (u64, DecodedImage)>,
    avatars: &HashMap<String, DecodedImage>,
    width: u32,
    height: u32,
    t_ms: u64,
) -> Result<Vec<u8>, String> {
    let state = RoomTimelineState::at(manifest, t_ms);
    let mut active_frames: HashMap<String, DecodedImage> = HashMap::new();
    for p in &state.participants {
        if !p.present {
            continue;
        }
        let Some(tid) = p.active_video_track_id.as_ref() else {
            continue;
        };
        if let Some(reader) = readers.get_mut(tid)
            && let Some((meta, raw)) = reader.read_frame_at(t_ms)
        {
            let cached_same = decode_cache
                .get(tid)
                .is_some_and(|(pts, _)| *pts == meta.pts_ms);
            if !cached_same
                && meta.codec != CODEC_H264
                && let Some(img) = decode_jpeg_to_rgba(&raw)
            {
                decode_cache.insert(tid.clone(), (meta.pts_ms, img));
            }
            if let Some((_, img)) = decode_cache.get(tid) {
                active_frames.insert(tid.clone(), img.clone());
            }
        }
    }
    let rgba = render_stage_frame(width, height, &state, &active_frames, avatars);
    encode_rgba_to_jpeg(&rgba, width, height, 85)
}

#[allow(clippy::too_many_arguments)]
fn merge_multi_track(
    base_dir: &Path,
    manifest: &RecordingManifest,
    video_metas: &[RecordedTrackMeta],
    audio_metas: &[RecordedTrackMeta],
    avatars: &HashMap<String, DecodedImage>,
    output_path: &Path,
    fmt: &str,
    fps: u32,
    duration_ms: u64,
) -> Result<(usize, usize), String> {
    let mut video_tracks: Vec<(RecordedTrackMeta, RawVideoTrackReader)> = Vec::new();
    for meta in video_metas {
        let p = base_dir.join(&meta.file);
        if let Ok(r) = RawVideoTrackReader::open(&p)
            && !r.frames.is_empty()
        {
            video_tracks.push((meta.clone(), r));
        }
    }
    let audio_tracks = load_audio_segments(base_dir, audio_metas);
    if video_tracks.is_empty() && audio_tracks.is_empty() {
        return Err("未找到任何可用的音视频原始轨道文件".to_owned());
    }

    let total_frames = ((duration_ms * fps as u64) / 1000).max(1);
    let v_count = video_tracks.len();
    let a_count = audio_tracks.len();

    if fmt == "ts" {
        let mut writer = DynamicMpegTsWriter::create(output_path)?;
        let aligned_audios: Vec<(RecordedTrackMeta, Vec<i16>)> = audio_tracks
            .iter()
            .map(|(m, pcm)| {
                (
                    m.clone(),
                    align_single_audio_track(duration_ms, m.start_ms, pcm),
                )
            })
            .collect();

        for idx in 0..total_frames {
            let t_ms = idx * 1000 / fps as u64;
            let next_ms = (idx + 1) * 1000 / fps as u64;

            let mut active_streams = Vec::new();
            let mut active_video_indices = Vec::new();
            let mut active_audio_indices = Vec::new();

            for (i, (meta, reader)) in video_tracks.iter().enumerate() {
                let end_ms = meta.end_ms.max(meta.start_ms + 1);
                if t_ms >= meta.start_ms && t_ms <= end_ms {
                    let is_h264 = reader.frames.first().is_some_and(|f| f.codec == CODEC_H264);
                    active_streams.push(TsElementaryStream {
                        pid: 0x0101 + i as u16,
                        stream_type: if is_h264 {
                            TS_STREAM_H264
                        } else {
                            TS_STREAM_MJPEG
                        },
                        stream_id: 0xe0 + (i as u8 & 0x0f),
                        descriptor_tag: if is_h264 { *b"H264" } else { *b"MJPG" },
                    });
                    active_video_indices.push(i);
                }
            }
            for (j, (meta, _)) in aligned_audios.iter().enumerate() {
                let end_ms = meta.end_ms.max(meta.start_ms + 1);
                if t_ms >= meta.start_ms && t_ms <= end_ms {
                    active_streams.push(TsElementaryStream {
                        pid: 0x0201 + j as u16,
                        stream_type: TS_STREAM_LPCM,
                        stream_id: 0xbd,
                        descriptor_tag: *b"LPCM",
                    });
                    active_audio_indices.push(j);
                }
            }
            if !active_streams.is_empty() {
                writer.set_active_streams(active_streams)?;
            }
            for i in active_video_indices {
                let (_, reader) = &mut video_tracks[i];
                if let Some((_, raw)) = reader.read_frame_at(t_ms) {
                    writer.push_pes(0x0101 + i as u16, 0xe0 + (i as u8 & 0x0f), t_ms, &raw)?;
                }
            }
            for j in active_audio_indices {
                let (_, aligned) = &aligned_audios[j];
                let slice = pcm_slice_for_window(aligned, t_ms, next_ms);
                if !slice.is_empty() {
                    writer.push_pes(0x0201 + j as u16, 0xbd, t_ms, &pcm_to_le_bytes(slice))?;
                }
            }
        }
        writer.finalize()?;
        return Ok((v_count, a_count));
    }

    // MKV 与 MP4 多轨模式：每个轨道完整覆盖总时长，无画面部分用占位图填充，无声部分填静音
    let mut placeholders: Vec<Vec<u8>> = Vec::with_capacity(video_tracks.len());
    let mut track_dims: Vec<(u32, u32)> = Vec::with_capacity(video_tracks.len());
    for (meta, reader) in &video_tracks {
        let w = meta
            .width
            .max(reader.frames.first().map(|f| f.width).unwrap_or(640))
            .max(320);
        let h = meta
            .height
            .max(reader.frames.first().map(|f| f.height).unwrap_or(360))
            .max(180);
        let ph_rgba = render_placeholder_frame(w, h, &meta.user_id, avatars.get(&meta.user_id));
        let ph_jpeg = encode_rgba_to_jpeg(&ph_rgba, w, h, 80)?;
        placeholders.push(ph_jpeg);
        track_dims.push((w, h));
    }

    let aligned_audios: Vec<(RecordedTrackMeta, Vec<i16>)> = audio_tracks
        .iter()
        .map(|(m, pcm)| {
            (
                m.clone(),
                align_single_audio_track(duration_ms, m.start_ms, pcm),
            )
        })
        .collect();

    if fmt == "mkv" {
        let mut defs = Vec::new();
        for (i, (meta, _)) in video_tracks.iter().enumerate() {
            let (w, h) = track_dims[i];
            defs.push(MkvTrackDef {
                number: (i + 1) as u64,
                name: format_track_label(manifest, meta),
                is_video: true,
                width: w,
                height: h,
                sample_rate: 0,
                channels: 0,
            });
        }
        for (j, (meta, _)) in aligned_audios.iter().enumerate() {
            defs.push(MkvTrackDef {
                number: (video_tracks.len() + j + 1) as u64,
                name: format_track_label(manifest, meta),
                is_video: false,
                width: 0,
                height: 0,
                sample_rate: AUDIO_SR,
                channels: AUDIO_CH,
            });
        }
        let mut writer = MkvWriter::create(output_path, duration_ms, &defs)?;
        for idx in 0..total_frames {
            let t_ms = idx * 1000 / fps as u64;
            let next_ms = (idx + 1) * 1000 / fps as u64;
            for (i, (meta, reader)) in video_tracks.iter_mut().enumerate() {
                let end_ms = meta.end_ms.max(meta.start_ms + 1);
                let data = if t_ms >= meta.start_ms && t_ms <= end_ms {
                    reader
                        .read_frame_at(t_ms)
                        .filter(|(f, _)| f.codec != CODEC_H264)
                        .map(|(_, bytes)| bytes)
                        .unwrap_or_else(|| placeholders[i].clone())
                } else {
                    placeholders[i].clone()
                };
                writer.push_block(&MkvBlock {
                    track_number: (i + 1) as u64,
                    pts_ms: t_ms,
                    keyframe: true,
                    data,
                })?;
            }
            for (j, (_, aligned)) in aligned_audios.iter().enumerate() {
                let slice = pcm_slice_for_window(aligned, t_ms, next_ms);
                if !slice.is_empty() {
                    writer.push_block(&MkvBlock {
                        track_number: (video_tracks.len() + j + 1) as u64,
                        pts_ms: t_ms,
                        keyframe: true,
                        data: pcm_to_le_bytes(slice),
                    })?;
                }
            }
        }
        writer.finalize()?;
        return Ok((v_count, a_count));
    }

    // MP4 多轨模式
    let mut writer = MultiTrackMp4Writer::create(output_path)?;
    let mut v_indices = Vec::with_capacity(video_tracks.len());
    for (i, (meta, _)) in video_tracks.iter().enumerate() {
        let (w, h) = track_dims[i];
        v_indices.push(writer.add_video_track(format_track_label(manifest, meta), w, h, fps));
    }
    let mut a_indices = Vec::with_capacity(aligned_audios.len());
    for (meta, _) in &aligned_audios {
        a_indices.push(writer.add_audio_track(
            format_track_label(manifest, meta),
            AUDIO_SR,
            AUDIO_CH,
        ));
    }
    for idx in 0..total_frames {
        let t_ms = idx * 1000 / fps as u64;
        let next_ms = (idx + 1) * 1000 / fps as u64;
        for (i, (meta, reader)) in video_tracks.iter_mut().enumerate() {
            let end_ms = meta.end_ms.max(meta.start_ms + 1);
            let frame_bytes = if t_ms >= meta.start_ms && t_ms <= end_ms {
                reader
                    .read_frame_at(t_ms)
                    .filter(|(f, _)| f.codec != CODEC_H264)
                    .map(|(_, bytes)| bytes)
                    .unwrap_or_else(|| placeholders[i].clone())
            } else {
                placeholders[i].clone()
            };
            writer.push_video_jpeg(v_indices[i], &frame_bytes)?;
        }
        for (j, (_, aligned)) in aligned_audios.iter().enumerate() {
            let slice = pcm_slice_for_window(aligned, t_ms, next_ms);
            if !slice.is_empty() {
                writer.push_audio_pcm(a_indices[j], slice)?;
            }
        }
    }
    writer.finalize()?;
    Ok((v_count, a_count))
}

fn format_track_label(manifest: &RecordingManifest, meta: &RecordedTrackMeta) -> String {
    let user_name = if !meta.user_name.is_empty() {
        meta.user_name.as_str()
    } else {
        manifest
            .participants
            .iter()
            .find(|p| p.user_id == meta.user_id)
            .map(|p| p.name.as_str())
            .unwrap_or(meta.user_id.as_str())
    };
    let kind_cn = if meta.kind == "video" {
        "视频"
    } else {
        "音频"
    };
    if user_name.is_empty() {
        format!("{} {}", meta.source, kind_cn)
    } else {
        format!("{} {} {}", user_name, meta.source, kind_cn)
    }
}
