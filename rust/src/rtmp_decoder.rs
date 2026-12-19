//! 将本地 RTMP 推流收到的 FLV H.264/HEVC 视频标签实时解码为预览 JPEG 帧，供通话主画面与远程画面渲染使用。
use std::{
    io::{Read, Write},
    process::{Child, Command, Stdio},
    sync::{Arc, Mutex},
    thread,
};

#[cfg(windows)]
use std::os::windows::process::CommandExt;

#[cfg(windows)]
const CREATE_NO_WINDOW: u32 = 0x0800_0000;

/// 封装每个房间的异步 FLV->MJPEG 解码子进程（按需启动，无 ffmpeg 时安全降级）。
pub struct RtmpFrameDecoder {
    stdin: Option<std::process::ChildStdin>,
    child: Option<Child>,
    latest_jpeg: Arc<Mutex<Vec<u8>>>,
    sent_header: bool,
    disabled: bool,
}

impl RtmpFrameDecoder {
    pub fn new() -> Self {
        Self {
            stdin: None,
            child: None,
            latest_jpeg: Arc::new(Mutex::new(Vec::new())),
            sent_header: false,
            disabled: false,
        }
    }

    pub fn latest_jpeg(&self) -> Vec<u8> {
        self.latest_jpeg.lock().map(|v| v.clone()).unwrap_or_default()
    }

    pub fn reset(&mut self) {
        self.stdin.take();
        if let Some(mut c) = self.child.take() {
            let _ = c.kill();
            let _ = c.wait();
        }
        if let Ok(mut buf) = self.latest_jpeg.lock() {
            buf.clear();
        }
        self.sent_header = false;
    }

    fn ensure_started(&mut self) -> bool {
        if self.disabled {
            return false;
        }
        if self.stdin.is_some() {
            return true;
        }
        let mut cmd = Command::new("ffmpeg");
        cmd.args([
            "-hide_banner",
            "-loglevel",
            "error",
            "-f",
            "flv",
            "-i",
            "pipe:0",
            "-vf",
            "fps=15,scale='min(960,iw)':-2",
            "-f",
            "mjpeg",
            "-q:v",
            "6",
            "pipe:1",
        ])
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::null());
        #[cfg(windows)]
        cmd.creation_flags(CREATE_NO_WINDOW);

        let Ok(mut child) = cmd.spawn() else {
            self.disabled = true;
            return false;
        };
        let Some(stdin) = child.stdin.take() else {
            let _ = child.kill();
            self.disabled = true;
            return false;
        };
        let Some(mut stdout) = child.stdout.take() else {
            let _ = child.kill();
            self.disabled = true;
            return false;
        };

        let out_slot = self.latest_jpeg.clone();
        thread::spawn(move || {
            let mut acc = Vec::<u8>::with_capacity(128 * 1024);
            let mut chunk = [0u8; 16384];
            while let Ok(n) = stdout.read(&mut chunk) {
                if n == 0 {
                    break;
                }
                acc.extend_from_slice(&chunk[..n]);
                // 在字节流中查找 SOI (FF D8) .. EOI (FF D9) 完整 JPEG 帧。
                loop {
                    let Some(soi) = find_marker(&acc, 0xFF, 0xD8) else {
                        if acc.len() > 2 * 1024 * 1024 {
                            acc.clear();
                        }
                        break;
                    };
                    if soi > 0 {
                        acc.drain(..soi);
                    }
                    let Some(eoi_rel) = find_marker(&acc[2..], 0xFF, 0xD9) else {
                        if acc.len() > 4 * 1024 * 1024 {
                            acc.clear();
                        }
                        break;
                    };
                    let frame_end = 2 + eoi_rel + 2;
                    let frame = acc[..frame_end].to_vec();
                    acc.drain(..frame_end);
                    if let Ok(mut slot) = out_slot.lock() {
                        *slot = frame;
                    }
                }
            }
        });

        self.stdin = Some(stdin);
        self.child = Some(child);
        self.sent_header = false;
        true
    }

    /// 喂入一条 RTMP 视频标签负载（含 FLV VideoTagHeader），写入标准 FLV 封装供实时解码。
    pub fn push_flv_video_tag(&mut self, timestamp_ms: u32, payload: &[u8]) {
        if payload.is_empty() || !self.ensure_started() {
            return;
        }
        let Some(stdin) = self.stdin.as_mut() else {
            return;
        };
        if !self.sent_header {
            // FLV Header (9 bytes, video only = 0x01) + PreviousTagSize0 (4 bytes)
            const FLV_HEADER: [u8; 13] = [
                b'F', b'L', b'V', 0x01, 0x01, 0x00, 0x00, 0x00, 0x09, 0x00, 0x00, 0x00, 0x00,
            ];
            if stdin.write_all(&FLV_HEADER).is_err() {
                self.reset();
                return;
            }
            self.sent_header = true;
        }
        let len = payload.len() as u32;
        let tag_header: [u8; 11] = [
            9, // video tag
            ((len >> 16) & 0xFF) as u8,
            ((len >> 8) & 0xFF) as u8,
            (len & 0xFF) as u8,
            ((timestamp_ms >> 16) & 0xFF) as u8,
            ((timestamp_ms >> 8) & 0xFF) as u8,
            (timestamp_ms & 0xFF) as u8,
            ((timestamp_ms >> 24) & 0xFF) as u8,
            0,
            0,
            0,
        ];
        let prev_size = (11 + len).to_be_bytes();
        if stdin.write_all(&tag_header).is_err()
            || stdin.write_all(payload).is_err()
            || stdin.write_all(&prev_size).is_err()
        {
            self.reset();
        }
    }
}

impl Drop for RtmpFrameDecoder {
    fn drop(&mut self) {
        self.reset();
    }
}

fn find_marker(buf: &[u8], a: u8, b: u8) -> Option<usize> {
    if buf.len() < 2 {
        return None;
    }
    buf.windows(2).position(|w| w[0] == a && w[1] == b)
}
