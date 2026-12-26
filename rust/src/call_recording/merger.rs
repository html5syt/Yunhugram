//! 通话分轨录制的事后合并与重渲染引擎（流式低内存、支持数小时超长录制、暂停与恢复、安全取消）。
//! 绝不删除或改动任何原始录制文件与操作记录文件。
use serde_json::{Value, json};
use std::{
    collections::HashMap,
    fs,
    path::{Path, PathBuf},
};

use super::{
    manifest::{MergeRequest, RecordedTrackMeta, RecordingManifest, load_manifest},
    merge_job::MergeControl,
    mpeg1_intra::encode_rgba_to_mpeg1_iframe,
    mux_mkv::{MkvBlock, MkvTrackDef, MkvWriter},
    mux_mp4::MultiTrackMp4Writer,
    mux_ts::{
        DynamicMpegTsWriter, TS_STREAM_H264, TS_STREAM_HDMV_LPCM, TS_STREAM_MPEG1_VIDEO,
        TsElementaryStream,
    },
    raw_tracks::{
        CODEC_H264, IndexedVideoFrame, RawVideoTrackReader, StreamingWavTrackReader,
        mix_streaming_audio_window,
    },
    stage_renderer::{
        DecodedImage, RoomTimelineState, decode_image_to_rgba, encode_rgba_to_jpeg,
        load_avatars_map, render_placeholder_frame, render_stage_frame,
    },
};

const AUDIO_SR: u32 = 48_000;
const AUDIO_CH: u16 = 2;
pub const ERR_CANCELLED: &str = "__MERGE_CANCELLED__";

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

pub fn merge_recording(req: &MergeRequest) -> Result<Value, String> {
    merge_recording_with_control(req, None)
}

/// 按合并参数执行离线流式合成或分轨封装，全过程支持暂停/继续/取消，绝不删除原始录制文件。
pub fn merge_recording_with_control(
    req: &MergeRequest,
    control: Option<&MergeControl>,
) -> Result<Value, String> {
    let manifest_path = Path::new(req.manifest_path.trim());
    let manifest = load_manifest(manifest_path)?;
    let base_dir = manifest_path
        .parent()
        .ok_or_else(|| "无法定位录制会话目录".to_owned())?;

    let fmt = req.normalized_format();
    let fps = req.fps.clamp(12, 60);
    let duration_ms = resolve_duration_ms(&manifest);
    let total_frames = ((duration_ms.saturating_mul(fps as u64)) / 1000).max(1);
    let output_path = resolve_output_path(req, base_dir, &manifest, fmt)?;
    if let Some(parent) = output_path.parent() {
        fs::create_dir_all(parent).map_err(|e| format!("无法创建输出目录：{e}"))?;
    }
    if let Some(ctrl) = control {
        ctrl.set_output_and_totals(
            output_path.to_string_lossy().to_string(),
            duration_ms,
            total_frames,
        );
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

    let res = if req.single_track {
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
            total_frames,
            control,
        )
        .map(|has_audio| {
            json!({
                "outputPath": output_path.to_string_lossy(),
                "format": fmt,
                "singleTrack": true,
                "width": w,
                "height": h,
                "fps": fps,
                "durationMs": duration_ms,
                "totalFrames": total_frames,
                "videoTrackCount": 1,
                "audioTrackCount": if has_audio { 1 } else { 0 },
                "rawPreserved": true,
            })
        })
    } else {
        merge_multi_track(
            base_dir,
            &manifest,
            &video_metas,
            &audio_metas,
            &avatars,
            &output_path,
            fmt,
            fps,
            duration_ms,
            total_frames,
            control,
        )
        .map(|(v_count, a_count)| {
            json!({
                "outputPath": output_path.to_string_lossy(),
                "format": fmt,
                "singleTrack": false,
                "width": 0,
                "height": 0,
                "fps": fps,
                "durationMs": duration_ms,
                "totalFrames": total_frames,
                "videoTrackCount": v_count,
                "audioTrackCount": a_count,
                "rawPreserved": true,
            })
        })
    };

    if res.is_err() {
        // 仅清理未完成的导出目标文件，绝不触碰任何原始录制文件与操作记录。
        let _ = fs::remove_file(&output_path);
    }
    res
}

fn check_ctrl(
    control: Option<&MergeControl>,
    frame: u64,
    total_frames: u64,
    current_ms: u64,
    total_ms: u64,
) -> Result<(), String> {
    if let Some(ctrl) = control
        && ctrl
            .checkpoint(frame, total_frames, current_ms, total_ms)
            .is_err()
    {
        return Err(ERR_CANCELLED.to_owned());
    }
    Ok(())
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

fn open_streaming_audios(
    base_dir: &Path,
    audio_metas: &[RecordedTrackMeta],
) -> Vec<(RecordedTrackMeta, StreamingWavTrackReader)> {
    let mut out = Vec::new();
    for meta in audio_metas {
        let p = base_dir.join(&meta.file);
        if let Ok(r) = StreamingWavTrackReader::open(&p, meta.start_ms)
            && r.total_src_frames > 0
        {
            out.push((meta.clone(), r));
        }
    }
    out
}

fn pcm_to_le_bytes(pcm: &[i16]) -> Vec<u8> {
    let mut out = Vec::with_capacity(pcm.len() * 2);
    for &s in pcm {
        out.extend_from_slice(&s.to_le_bytes());
    }
    out
}

#[derive(Clone, PartialEq, Eq)]
struct StageFrameKey {
    state_hash: u64,
    track_pts: Vec<(String, u64)>,
}

struct PreparedUniqueFrame {
    state: RoomTimelineState,
    reused_decoded: Vec<(String, u64)>,
}

enum BatchSlot {
    ReusePrev,
    Render { unique_idx: usize },
}

#[derive(Clone, Copy)]
enum SingleOutputCodec {
    Jpeg,
    Mpeg1,
}

type EncodedBatchFrame = (u64, u64, u64, Vec<u8>);

fn worker_count() -> usize {
    std::thread::available_parallelism()
        .map(|n| n.get().clamp(1, 8))
        .unwrap_or(4)
}

/// 并行批量渲染与编码单轨画面：
/// 1. 连续相同源帧 + 相同房间状态的帧直接复用上一帧已编码字节流（零解码、零渲染、零编码）；
/// 2. 批次内所有不同帧通过 `std::thread::scope` 跨多核并行解码、合成与编码，按原序返回写入封装器。
#[allow(clippy::too_many_arguments)]
fn encode_single_stage_batch(
    manifest: &RecordingManifest,
    readers: &mut HashMap<String, RawVideoTrackReader>,
    decode_cache: &mut HashMap<String, (u64, DecodedImage)>,
    avatars: &HashMap<String, DecodedImage>,
    width: u32,
    height: u32,
    fps: u32,
    codec: SingleOutputCodec,
    start_idx: u64,
    end_idx: u64,
    last_key: &mut Option<StageFrameKey>,
    last_encoded: &mut Option<Vec<u8>>,
) -> Result<Vec<EncodedBatchFrame>, String> {
    let count = (end_idx - start_idx) as usize;
    let mut slots: Vec<(u64, u64, u64, BatchSlot)> = Vec::with_capacity(count);
    let mut unique_jobs: Vec<PreparedUniqueFrame> = Vec::new();
    let mut batch_raw_needed: HashMap<(String, u64), IndexedVideoFrame> = HashMap::new();

    for idx in start_idx..end_idx {
        let t_ms = idx.saturating_mul(1000) / fps as u64;
        let next_ms = (idx + 1).saturating_mul(1000) / fps as u64;
        let state = RoomTimelineState::at(manifest, t_ms);
        let mut track_pts: Vec<(String, u64)> = Vec::new();
        for p in &state.participants {
            if !p.present {
                continue;
            }
            let Some(tid) = p.active_video_track_id.as_ref() else {
                continue;
            };
            if let Some(reader) = readers.get(tid)
                && let Some(meta) = reader.find_frame_meta_at(t_ms)
                && meta.codec != CODEC_H264
            {
                track_pts.push((tid.clone(), meta.pts_ms));
                let in_cache = decode_cache
                    .get(tid)
                    .is_some_and(|(pts, _)| *pts == meta.pts_ms);
                if !in_cache {
                    batch_raw_needed
                        .entry((tid.clone(), meta.pts_ms))
                        .or_insert(meta);
                }
            }
        }
        let key = StageFrameKey {
            state_hash: state.visual_fingerprint(),
            track_pts: track_pts.clone(),
        };
        if last_key.as_ref() == Some(&key) && last_encoded.is_some() {
            slots.push((idx, t_ms, next_ms, BatchSlot::ReusePrev));
            continue;
        }
        *last_key = Some(key);
        let unique_idx = unique_jobs.len();
        unique_jobs.push(PreparedUniqueFrame {
            state,
            reused_decoded: track_pts,
        });
        slots.push((idx, t_ms, next_ms, BatchSlot::Render { unique_idx }));
    }

    if !batch_raw_needed.is_empty() {
        let mut to_decode: Vec<(String, u64, Vec<u8>)> = Vec::with_capacity(batch_raw_needed.len());
        for ((tid, pts_ms), meta) in batch_raw_needed {
            if let Some(reader) = readers.get_mut(&tid)
                && let Some(raw) = reader.read_frame_bytes(&meta)
            {
                to_decode.push((tid, pts_ms, raw));
            }
        }
        let workers = worker_count().min(to_decode.len().max(1));
        let mut decoded_pairs: Vec<(String, u64, DecodedImage)> =
            Vec::with_capacity(to_decode.len());
        if workers <= 1 || to_decode.len() <= 1 {
            for (tid, pts_ms, raw) in to_decode {
                if let Some(img) = decode_image_to_rgba(&raw) {
                    decoded_pairs.push((tid, pts_ms, img));
                }
            }
        } else {
            let chunk_size = to_decode.len().div_ceil(workers);
            let mut results: Vec<Vec<(String, u64, DecodedImage)>> = Vec::new();
            std::thread::scope(|s| {
                let mut handles = Vec::new();
                for chunk in to_decode.chunks(chunk_size) {
                    handles.push(s.spawn(move || {
                        let mut local = Vec::with_capacity(chunk.len());
                        for (tid, pts_ms, raw) in chunk {
                            if let Some(img) = decode_image_to_rgba(raw) {
                                local.push((tid.clone(), *pts_ms, img));
                            }
                        }
                        local
                    }));
                }
                for h in handles {
                    if let Ok(part) = h.join() {
                        results.push(part);
                    }
                }
            });
            for part in results {
                decoded_pairs.extend(part);
            }
        }
        let mut batch_decoded: HashMap<(String, u64), DecodedImage> =
            HashMap::with_capacity(decoded_pairs.len() + decode_cache.len());
        for (tid, (pts, img)) in decode_cache.iter() {
            batch_decoded.insert((tid.clone(), *pts), img.clone());
        }
        for (tid, pts_ms, img) in decoded_pairs {
            batch_decoded.insert((tid.clone(), pts_ms), img.clone());
            let should_update = decode_cache
                .get(&tid)
                .is_none_or(|(old_pts, _)| pts_ms >= *old_pts);
            if should_update {
                decode_cache.insert(tid, (pts_ms, img));
            }
        }

        let encoded_unique = parallel_render_and_encode(
            &unique_jobs,
            &batch_decoded,
            avatars,
            width,
            height,
            fps,
            codec,
        )?;
        return assemble_batch_outputs(slots, encoded_unique, last_encoded);
    }

    let mut batch_decoded: HashMap<(String, u64), DecodedImage> =
        HashMap::with_capacity(decode_cache.len());
    for (tid, (pts, img)) in decode_cache.iter() {
        batch_decoded.insert((tid.clone(), *pts), img.clone());
    }
    let encoded_unique = parallel_render_and_encode(
        &unique_jobs,
        &batch_decoded,
        avatars,
        width,
        height,
        fps,
        codec,
    )?;
    assemble_batch_outputs(slots, encoded_unique, last_encoded)
}

fn parallel_render_and_encode(
    unique_jobs: &[PreparedUniqueFrame],
    batch_decoded: &HashMap<(String, u64), DecodedImage>,
    avatars: &HashMap<String, DecodedImage>,
    width: u32,
    height: u32,
    fps: u32,
    codec: SingleOutputCodec,
) -> Result<Vec<Vec<u8>>, String> {
    if unique_jobs.is_empty() {
        return Ok(Vec::new());
    }
    let encode_one = |job: &PreparedUniqueFrame| -> Result<Vec<u8>, String> {
        let mut active_frames: HashMap<String, DecodedImage> =
            HashMap::with_capacity(job.reused_decoded.len());
        for (tid, pts_ms) in &job.reused_decoded {
            if let Some(img) = batch_decoded.get(&(tid.clone(), *pts_ms)) {
                active_frames.insert(tid.clone(), img.clone());
            }
        }
        let rgba = render_stage_frame(width, height, &job.state, &active_frames, avatars);
        match codec {
            SingleOutputCodec::Jpeg => encode_rgba_to_jpeg(&rgba, width, height, 90),
            SingleOutputCodec::Mpeg1 => {
                Ok(encode_rgba_to_mpeg1_iframe(&rgba, width, height, fps, 4))
            }
        }
    };

    let workers = worker_count().min(unique_jobs.len());
    if workers <= 1 {
        return unique_jobs.iter().map(encode_one).collect();
    }

    let chunk_size = unique_jobs.len().div_ceil(workers);
    let mut out = Vec::with_capacity(unique_jobs.len());
    let mut first_err: Option<String> = None;
    std::thread::scope(|s| {
        let mut handles = Vec::new();
        for chunk in unique_jobs.chunks(chunk_size) {
            handles.push(s.spawn(move || {
                let mut local = Vec::with_capacity(chunk.len());
                for job in chunk {
                    local.push(encode_one(job)?);
                }
                Ok::<Vec<Vec<u8>>, String>(local)
            }));
        }
        for h in handles {
            match h.join() {
                Ok(Ok(part)) => out.extend(part),
                Ok(Err(e)) => {
                    if first_err.is_none() {
                        first_err = Some(e);
                    }
                }
                Err(_) => {
                    if first_err.is_none() {
                        first_err = Some("并行渲染线程异常退出".to_owned());
                    }
                }
            }
        }
    });
    if let Some(err) = first_err {
        return Err(err);
    }
    Ok(out)
}

fn assemble_batch_outputs(
    slots: Vec<(u64, u64, u64, BatchSlot)>,
    encoded_unique: Vec<Vec<u8>>,
    last_encoded: &mut Option<Vec<u8>>,
) -> Result<Vec<EncodedBatchFrame>, String> {
    let mut out = Vec::with_capacity(slots.len());
    for (idx, t_ms, next_ms, slot) in slots {
        match slot {
            BatchSlot::ReusePrev => {
                let bytes = last_encoded
                    .clone()
                    .ok_or_else(|| "帧缓存状态异常".to_owned())?;
                out.push((idx, t_ms, next_ms, bytes));
            }
            BatchSlot::Render { unique_idx } => {
                let bytes = encoded_unique
                    .get(unique_idx)
                    .cloned()
                    .ok_or_else(|| "并行编码结果缺失".to_owned())?;
                *last_encoded = Some(bytes.clone());
                out.push((idx, t_ms, next_ms, bytes));
            }
        }
    }
    Ok(out)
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
    total_frames: u64,
    control: Option<&MergeControl>,
) -> Result<bool, String> {
    let mut readers: HashMap<String, RawVideoTrackReader> = HashMap::new();
    for meta in video_metas {
        let p = base_dir.join(&meta.file);
        if let Ok(r) = RawVideoTrackReader::open(&p) {
            readers.insert(meta.track_id.clone(), r);
        }
    }

    let mut audio_readers: Vec<StreamingWavTrackReader> =
        open_streaming_audios(base_dir, audio_metas)
            .into_iter()
            .map(|(_, r)| r)
            .collect();
    let has_audio = !audio_readers.is_empty();
    let mut decode_cache: HashMap<String, (u64, DecodedImage)> = HashMap::new();
    let mut last_key: Option<StageFrameKey> = None;
    let mut last_encoded: Option<Vec<u8>> = None;
    let batch_size = (worker_count() * 3).clamp(4, 24) as u64;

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
            let mut start = 0u64;
            while start < total_frames {
                let end = (start + batch_size).min(total_frames);
                let first_t = start.saturating_mul(1000) / fps as u64;
                check_ctrl(control, start, total_frames, first_t, duration_ms)?;
                let frames = encode_single_stage_batch(
                    manifest,
                    &mut readers,
                    &mut decode_cache,
                    avatars,
                    width,
                    height,
                    fps,
                    SingleOutputCodec::Jpeg,
                    start,
                    end,
                    &mut last_key,
                    &mut last_encoded,
                )?;
                for (idx, t_ms, next_ms, jpeg) in frames {
                    check_ctrl(control, idx, total_frames, t_ms, duration_ms)?;
                    writer.push_block(&MkvBlock {
                        track_number: 1,
                        pts_ms: t_ms,
                        keyframe: true,
                        data: jpeg,
                    })?;
                    if has_audio {
                        let slice = mix_streaming_audio_window(&mut audio_readers, t_ms, next_ms);
                        if !slice.is_empty() {
                            writer.push_block(&MkvBlock {
                                track_number: 2,
                                pts_ms: t_ms,
                                keyframe: true,
                                data: pcm_to_le_bytes(&slice),
                            })?;
                        }
                    }
                }
                start = end;
            }
            writer.finalize()?;
            Ok(has_audio)
        }
        "ts" => {
            let mut writer = DynamicMpegTsWriter::create(output_path)?;
            let mut streams = vec![TsElementaryStream {
                pid: 0x0101,
                stream_type: TS_STREAM_MPEG1_VIDEO,
                stream_id: 0xe0,
                descriptor_tag: *b"MPG1",
            }];
            if has_audio {
                streams.push(TsElementaryStream {
                    pid: 0x0201,
                    stream_type: TS_STREAM_HDMV_LPCM,
                    stream_id: 0xbd,
                    descriptor_tag: *b"HDMV",
                });
            }
            writer.set_active_streams(streams)?;
            let mut start = 0u64;
            while start < total_frames {
                let end = (start + batch_size).min(total_frames);
                let first_t = start.saturating_mul(1000) / fps as u64;
                check_ctrl(control, start, total_frames, first_t, duration_ms)?;
                let frames = encode_single_stage_batch(
                    manifest,
                    &mut readers,
                    &mut decode_cache,
                    avatars,
                    width,
                    height,
                    fps,
                    SingleOutputCodec::Mpeg1,
                    start,
                    end,
                    &mut last_key,
                    &mut last_encoded,
                )?;
                for (idx, t_ms, next_ms, mpg1) in frames {
                    check_ctrl(control, idx, total_frames, t_ms, duration_ms)?;
                    writer.push_video_pes(0x0101, 0xe0, t_ms, &mpg1)?;
                    if has_audio {
                        let slice = mix_streaming_audio_window(&mut audio_readers, t_ms, next_ms);
                        if !slice.is_empty() {
                            writer.push_hdmv_lpcm(0x0201, t_ms, &slice)?;
                        }
                    }
                }
                start = end;
            }
            writer.finalize()?;
            Ok(has_audio)
        }
        _ => {
            let mut writer = MultiTrackMp4Writer::create(output_path)?;
            let v_idx = writer.add_video_track("通话主画面".to_owned(), width, height, fps);
            let a_idx = if has_audio {
                Some(writer.add_audio_track("通话混音".to_owned(), AUDIO_SR, AUDIO_CH))
            } else {
                None
            };
            let mut start = 0u64;
            while start < total_frames {
                let end = (start + batch_size).min(total_frames);
                let first_t = start.saturating_mul(1000) / fps as u64;
                check_ctrl(control, start, total_frames, first_t, duration_ms)?;
                let frames = encode_single_stage_batch(
                    manifest,
                    &mut readers,
                    &mut decode_cache,
                    avatars,
                    width,
                    height,
                    fps,
                    SingleOutputCodec::Jpeg,
                    start,
                    end,
                    &mut last_key,
                    &mut last_encoded,
                )?;
                for (idx, t_ms, next_ms, jpeg) in frames {
                    check_ctrl(control, idx, total_frames, t_ms, duration_ms)?;
                    writer.push_video_jpeg(v_idx, &jpeg)?;
                    if let Some(ai) = a_idx {
                        let slice = mix_streaming_audio_window(&mut audio_readers, t_ms, next_ms);
                        if !slice.is_empty() {
                            writer.push_audio_pcm(ai, &slice)?;
                        }
                    }
                }
                start = end;
            }
            writer.finalize()?;
            Ok(has_audio)
        }
    }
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
    total_frames: u64,
    control: Option<&MergeControl>,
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
    let mut audio_tracks = open_streaming_audios(base_dir, audio_metas);
    if video_tracks.is_empty() && audio_tracks.is_empty() {
        return Err("未找到任何可用的音视频原始轨道文件".to_owned());
    }

    let v_count = video_tracks.len();
    let a_count = audio_tracks.len();

    if fmt == "ts" {
        let mut writer = DynamicMpegTsWriter::create(output_path)?;
        let mut mpg1_cache: HashMap<usize, (u64, Vec<u8>)> = HashMap::new();
        for idx in 0..total_frames {
            let t_ms = idx.saturating_mul(1000) / fps as u64;
            let next_ms = (idx + 1).saturating_mul(1000) / fps as u64;
            check_ctrl(control, idx, total_frames, t_ms, duration_ms)?;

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
                            TS_STREAM_MPEG1_VIDEO
                        },
                        stream_id: 0xe0 + (i as u8 & 0x0f),
                        descriptor_tag: if is_h264 { *b"H264" } else { *b"MPG1" },
                    });
                    active_video_indices.push(i);
                }
            }
            for (j, (meta, _)) in audio_tracks.iter().enumerate() {
                let end_ms = meta.end_ms.max(meta.start_ms + 1);
                if t_ms >= meta.start_ms && t_ms <= end_ms {
                    active_streams.push(TsElementaryStream {
                        pid: 0x0201 + j as u16,
                        stream_type: TS_STREAM_HDMV_LPCM,
                        stream_id: 0xbd,
                        descriptor_tag: *b"HDMV",
                    });
                    active_audio_indices.push(j);
                }
            }
            if !active_streams.is_empty() {
                writer.set_active_streams(active_streams)?;
            }
            for i in active_video_indices {
                let (_, reader) = &mut video_tracks[i];
                if let Some((fmeta, raw)) = reader.read_frame_at(t_ms) {
                    if fmeta.codec == CODEC_H264 {
                        writer.push_video_pes(
                            0x0101 + i as u16,
                            0xe0 + (i as u8 & 0x0f),
                            t_ms,
                            &raw,
                        )?;
                    } else {
                        let need_encode = mpg1_cache
                            .get(&i)
                            .is_none_or(|(pts, _)| *pts != fmeta.pts_ms);
                        if need_encode && let Some(img) = decode_image_to_rgba(&raw) {
                            let encoded = encode_rgba_to_mpeg1_iframe(
                                &img.rgba,
                                img.width as u32,
                                img.height as u32,
                                fps,
                                4,
                            );
                            mpg1_cache.insert(i, (fmeta.pts_ms, encoded));
                        }
                        if let Some((_, encoded)) = mpg1_cache.get(&i) {
                            writer.push_video_pes(
                                0x0101 + i as u16,
                                0xe0 + (i as u8 & 0x0f),
                                t_ms,
                                encoded,
                            )?;
                        }
                    }
                }
            }
            for j in active_audio_indices {
                let (_, reader) = &mut audio_tracks[j];
                let slice = reader.read_48k_stereo_window(t_ms, next_ms);
                if !slice.is_empty() {
                    writer.push_hdmv_lpcm(0x0201 + j as u16, t_ms, &slice)?;
                }
            }
        }
        writer.finalize()?;
        return Ok((v_count, a_count));
    }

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
        let ph_jpeg = encode_rgba_to_jpeg(&ph_rgba, w, h, 88)?;
        placeholders.push(ph_jpeg);
        track_dims.push((w, h));
    }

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
        for (j, (meta, _)) in audio_tracks.iter().enumerate() {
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
            let t_ms = idx.saturating_mul(1000) / fps as u64;
            let next_ms = (idx + 1).saturating_mul(1000) / fps as u64;
            check_ctrl(control, idx, total_frames, t_ms, duration_ms)?;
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
            for (j, (_, reader)) in audio_tracks.iter_mut().enumerate() {
                let slice = reader.read_48k_stereo_window(t_ms, next_ms);
                if !slice.is_empty() {
                    writer.push_block(&MkvBlock {
                        track_number: (video_tracks.len() + j + 1) as u64,
                        pts_ms: t_ms,
                        keyframe: true,
                        data: pcm_to_le_bytes(&slice),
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
    let mut a_indices = Vec::with_capacity(audio_tracks.len());
    for (meta, _) in &audio_tracks {
        a_indices.push(writer.add_audio_track(
            format_track_label(manifest, meta),
            AUDIO_SR,
            AUDIO_CH,
        ));
    }
    for idx in 0..total_frames {
        let t_ms = idx.saturating_mul(1000) / fps as u64;
        let next_ms = (idx + 1).saturating_mul(1000) / fps as u64;
        check_ctrl(control, idx, total_frames, t_ms, duration_ms)?;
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
        for (j, (_, reader)) in audio_tracks.iter_mut().enumerate() {
            let slice = reader.read_48k_stereo_window(t_ms, next_ms);
            if !slice.is_empty() {
                writer.push_audio_pcm(a_indices[j], &slice)?;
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
