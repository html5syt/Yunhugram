use super::*;
use base64::{Engine, engine::general_purpose::STANDARD as B64};
use serde_json::json;
use std::fs;

fn make_solid_jpeg(w: u32, h: u32, rgba: [u8; 4]) -> Vec<u8> {
    let mut buf = vec![0u8; (w * h * 4) as usize];
    for px in buf.as_chunks_mut::<4>().0 {
        px.copy_from_slice(&rgba);
    }
    stage_renderer::encode_rgba_to_jpeg(&buf, w, h, 85).expect("encode jpeg")
}

fn make_sine_pcm_bytes(samples_per_ch: usize) -> Vec<u8> {
    let mut bytes = Vec::with_capacity(samples_per_ch * 4);
    for i in 0..samples_per_ch {
        let v = ((i as f32 * 0.08).sin() * 8000.0) as i16;
        bytes.extend_from_slice(&v.to_le_bytes());
        bytes.extend_from_slice(&v.to_le_bytes());
    }
    bytes
}

#[test]
fn multi_track_record_and_merge_all_formats_preserve_raw_files() {
    let root = std::env::temp_dir().join(format!("yh_rec_test_{}", uuid::Uuid::new_v4().simple()));
    fs::create_dir_all(&root).unwrap();

    let mgr = CallRecordingManager::new();
    let started = mgr
        .start_session(root.to_str().unwrap(), "测试语音房间", true, true)
        .expect("start_session");
    let manifest_path = started["manifestPath"].as_str().unwrap().to_owned();
    let session_dir = PathBuf::from(started["sessionDir"].as_str().unwrap());

    mgr.sync_room(&json!({
        "title": "测试语音房间",
        "participants": [
            { "userId": "u1", "name": "张三" },
            { "userId": "u2", "name": "李四" }
        ]
    }))
    .unwrap();

    let avatar_jpg = make_solid_jpeg(64, 64, [46, 134, 222, 255]);
    mgr.save_avatar(&json!({
        "userId": "u1",
        "name": "张三",
        "jpegBase64": B64.encode(&avatar_jpg),
    }))
    .unwrap();

    let frame_a = make_solid_jpeg(160, 90, [220, 60, 60, 255]);
    let frame_b = make_solid_jpeg(160, 90, [60, 180, 90, 255]);
    let pcm = make_sine_pcm_bytes(4800);

    mgr.push_track_video(&json!({
        "trackId": "v_u1",
        "userId": "u1",
        "userName": "张三",
        "source": "camera",
        "width": 160,
        "height": 90,
        "jpegBase64": B64.encode(&frame_a),
    }))
    .unwrap();
    mgr.push_track_audio(&json!({
        "trackId": "a_u1",
        "userId": "u1",
        "userName": "张三",
        "source": "microphone",
        "sampleRate": 48000,
        "channels": 2,
        "pcmBase64": B64.encode(&pcm),
    }))
    .unwrap();

    mgr.record_event(&json!({
        "kind": "speaking",
        "userId": "u1",
        "userName": "张三",
        "valueBool": true,
    }))
    .unwrap();

    std::thread::sleep(std::time::Duration::from_millis(120));

    mgr.push_track_video(&json!({
        "trackId": "v_u2",
        "userId": "u2",
        "userName": "李四",
        "source": "screen",
        "width": 160,
        "height": 90,
        "jpegBase64": B64.encode(&frame_b),
    }))
    .unwrap();
    mgr.close_track("v_u1", "video").unwrap();

    std::thread::sleep(std::time::Duration::from_millis(120));

    let stopped = mgr.stop_session().expect("stop_session");
    assert_eq!(stopped["videoTrackCount"].as_u64(), Some(2));
    assert_eq!(stopped["audioTrackCount"].as_u64(), Some(1));

    let inspected = mgr.inspect_manifest(&manifest_path).expect("inspect");
    assert_eq!(inspected["videoTrackCount"].as_u64(), Some(2));
    assert_eq!(inspected["audioTrackCount"].as_u64(), Some(1));

    let out_single_mp4 = root.join("merged_single.mp4");
    let res1 = mgr
        .merge_recording(&json!({
            "manifestPath": manifest_path,
            "outputPath": out_single_mp4.to_string_lossy(),
            "format": "mp4",
            "singleTrack": true,
            "resolution": "720p",
            "fps": 12
        }))
        .expect("single mp4");
    assert_eq!(res1["singleTrack"], json!(true));
    assert_eq!(res1["width"], json!(1280));
    assert_eq!(res1["height"], json!(720));
    assert!(fs::metadata(&out_single_mp4).unwrap().len() > 2048);

    let out_multi_mkv = root.join("merged_multi.mkv");
    let res2 = mgr
        .merge_recording(&json!({
            "manifestPath": manifest_path,
            "outputPath": out_multi_mkv.to_string_lossy(),
            "format": "mkv",
            "singleTrack": false,
            "fps": 12
        }))
        .expect("multi mkv");
    assert_eq!(res2["videoTrackCount"], json!(2));
    assert_eq!(res2["audioTrackCount"], json!(1));
    assert!(fs::metadata(&out_multi_mkv).unwrap().len() > 2048);

    let out_single_ts = root.join("merged_single.ts");
    let res_ts_single = mgr
        .merge_recording(&json!({
            "manifestPath": manifest_path,
            "outputPath": out_single_ts.to_string_lossy(),
            "format": "ts",
            "singleTrack": true,
            "resolution": "480p",
            "fps": 12
        }))
        .expect("single ts");
    assert_eq!(res_ts_single["singleTrack"], json!(true));
    let single_ts_bytes = fs::read(&out_single_ts).unwrap();
    assert!(!single_ts_bytes.is_empty());
    assert_eq!(single_ts_bytes.len() % 188, 0);
    assert_eq!(single_ts_bytes[0], 0x47);

    let out_multi_ts = root.join("merged_multi.ts");
    let res3 = mgr
        .merge_recording(&json!({
            "manifestPath": manifest_path,
            "outputPath": out_multi_ts.to_string_lossy(),
            "format": "ts",
            "singleTrack": false,
            "fps": 12
        }))
        .expect("multi ts");
    assert_eq!(res3["videoTrackCount"], json!(2));
    let ts_bytes = fs::read(&out_multi_ts).unwrap();
    assert!(!ts_bytes.is_empty());
    assert_eq!(ts_bytes.len() % 188, 0);
    assert_eq!(ts_bytes[0], 0x47);

    let out_multi_mp4 = root.join("merged_multi.mp4");
    mgr.merge_recording(&json!({
        "manifestPath": manifest_path,
        "outputPath": out_multi_mp4.to_string_lossy(),
        "format": "mp4",
        "singleTrack": false,
        "fps": 12
    }))
    .expect("multi mp4");
    assert!(fs::metadata(&out_multi_mp4).unwrap().len() > 2048);

    assert!(Path::new(&manifest_path).exists());
    assert!(session_dir.join("tracks").exists());
    let track_files: Vec<_> = fs::read_dir(session_dir.join("tracks"))
        .unwrap()
        .filter_map(|e| e.ok())
        .collect();
    assert_eq!(track_files.len(), 3);
    assert!(session_dir.join("avatars/u1.jpg").exists());

    let _ = fs::remove_dir_all(&root);
}

#[test]
fn async_merge_job_supports_pause_resume_and_progress_events() {
    let root = std::env::temp_dir().join(format!("yh_rec_async_{}", uuid::Uuid::new_v4().simple()));
    fs::create_dir_all(&root).unwrap();

    let updates = std::sync::Arc::new(std::sync::Mutex::new(std::collections::VecDeque::new()));
    let mgr = CallRecordingManager::with_updates(updates.clone());
    let started = mgr
        .start_session(root.to_str().unwrap(), "异步合并测试", true, true)
        .expect("start_session");
    let manifest_path = started["manifestPath"].as_str().unwrap().to_owned();
    let session_dir = PathBuf::from(started["sessionDir"].as_str().unwrap());

    let avatar_jpg = make_solid_jpeg(48, 48, [80, 140, 220, 255]);
    let saved_avatar = mgr
        .save_avatar_bytes("u1", "王五", "https://example.com/a.jpg", &avatar_jpg)
        .expect("save_avatar_bytes");
    assert_eq!(saved_avatar["ok"], json!(true));
    assert_eq!(saved_avatar["isJpeg"], json!(true));
    assert!(session_dir.join("avatars/u1.jpg").exists());

    let frame = make_solid_jpeg(160, 90, [100, 180, 240, 255]);
    let pcm = make_sine_pcm_bytes(9600);
    mgr.push_track_video(&json!({
        "trackId": "v1",
        "userId": "u1",
        "userName": "王五",
        "source": "camera",
        "width": 160,
        "height": 90,
        "jpegBase64": B64.encode(&frame),
    }))
    .unwrap();
    mgr.push_track_audio(&json!({
        "trackId": "a1",
        "userId": "u1",
        "userName": "王五",
        "source": "room_mix",
        "sampleRate": 48000,
        "channels": 2,
        "pcmBase64": B64.encode(&pcm),
    }))
    .unwrap();
    std::thread::sleep(std::time::Duration::from_millis(80));
    mgr.stop_session().unwrap();

    let out_mp4 = root.join("async_out.mp4");
    let init = mgr
        .start_merge_job(
            &json!({
                "manifestPath": manifest_path,
                "outputPath": out_mp4.to_string_lossy(),
                "format": "mp4",
                "singleTrack": true,
                "resolution": "720p",
                "fps": 12
            }),
            7,
        )
        .expect("start_merge_job");
    assert_eq!(init["state"], json!("running"));
    assert_eq!(init["generation"], json!(7));

    let _ = mgr.pause_merge_job();
    let _ = mgr.resume_merge_job();

    let deadline = std::time::Instant::now() + std::time::Duration::from_secs(15);
    loop {
        let st = mgr.merge_job_status();
        if st["state"] == json!("completed") {
            assert_eq!(st["progress"], json!(1.0));
            break;
        }
        assert!(
            st["state"] != json!("failed"),
            "merge failed unexpectedly: {st}"
        );
        assert!(
            std::time::Instant::now() < deadline,
            "merge timed out: {st}"
        );
        std::thread::sleep(std::time::Duration::from_millis(30));
    }

    assert!(fs::metadata(&out_mp4).unwrap().len() > 2048);
    assert!(Path::new(&manifest_path).exists());
    assert!(session_dir.join("avatars/u1.jpg").exists());
    let drained: Vec<_> = updates.lock().unwrap().drain(..).collect();
    assert!(!drained.is_empty());
    assert!(drained.iter().all(|u| u["generation"] == json!(7)));

    let _ = fs::remove_dir_all(&root);
}

#[test]
fn single_track_ts_landscape_and_portrait_decodes_cleanly() {
    let root =
        std::env::temp_dir().join(format!("yh_rec_ts_val_{}", uuid::Uuid::new_v4().simple()));
    fs::create_dir_all(&root).unwrap();

    for landscape in [true, false] {
        let sub = root.join(if landscape { "land" } else { "port" });
        fs::create_dir_all(&sub).unwrap();
        let mgr = CallRecordingManager::new();
        let started = mgr
            .start_session(sub.to_str().unwrap(), "TS校验测试", true, landscape)
            .expect("start_session");
        let manifest_path = started["manifestPath"].as_str().unwrap().to_owned();
        mgr.sync_room(&json!({
            "title": "TS校验测试",
            "participants": [
                { "userId": "u1", "name": "Alice" },
                { "userId": "u2", "name": "Bob" }
            ]
        }))
        .unwrap();
        let frame = make_solid_jpeg(320, 180, [48, 128, 220, 255]);
        let pcm = make_sine_pcm_bytes(9600);
        mgr.push_track_video(&json!({
            "trackId": "v1",
            "userId": "u1",
            "userName": "Alice",
            "source": "camera",
            "width": 320,
            "height": 180,
            "jpegBase64": B64.encode(&frame),
        }))
        .unwrap();
        mgr.push_track_audio(&json!({
            "trackId": "a1",
            "userId": "u1",
            "userName": "Alice",
            "source": "microphone",
            "sampleRate": 48000,
            "channels": 2,
            "pcmBase64": B64.encode(&pcm),
        }))
        .unwrap();
        std::thread::sleep(std::time::Duration::from_millis(120));
        mgr.stop_session().unwrap();

        let out_ts = sub.join("verify.ts");
        let res = mgr
            .merge_recording(&json!({
                "manifestPath": manifest_path,
                "outputPath": out_ts.to_string_lossy(),
                "format": "ts",
                "singleTrack": true,
                "resolution": "480p",
                "fps": 12
            }))
            .expect("merge ts");
        if landscape {
            assert!(res["width"].as_u64().unwrap() > res["height"].as_u64().unwrap());
        } else {
            assert!(res["height"].as_u64().unwrap() > res["width"].as_u64().unwrap());
        }

        let ffmpeg = Path::new(r"C:\ffmpeg\bin\ffmpeg.exe");
        if ffmpeg.exists() {
            let output = std::process::Command::new(ffmpeg)
                .args(["-v", "error", "-i"])
                .arg(&out_ts)
                .args(["-f", "null", "-"])
                .output()
                .expect("run ffmpeg");
            let err_text = String::from_utf8_lossy(&output.stderr);
            assert!(
                output.status.success() && err_text.trim().is_empty(),
                "ffmpeg decode failed for landscape={landscape}: status={:?}, stderr={err_text}",
                output.status
            );
        }
    }

    let _ = fs::remove_dir_all(&root);
}
