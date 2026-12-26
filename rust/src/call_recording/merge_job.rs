//! 后台异步录制合并任务控制：支持实时进度推送、暂停与继续、安全取消（保留全部原始录制文件）。
use crate::socket::{self, Updates};
use serde_json::{Value, json};
use std::{
    sync::{
        Arc, Condvar, Mutex,
        atomic::{AtomicBool, Ordering},
    },
    time::Instant,
};

#[derive(Clone, Debug)]
pub struct MergeJobSnapshot {
    pub generation: u64,
    pub job_id: String,
    pub manifest_path: String,
    pub output_path: String,
    pub format: String,
    pub single_track: bool,
    pub state: String, // running | paused | completed | cancelled | failed
    pub progress: f64,
    pub current_ms: u64,
    pub total_ms: u64,
    pub current_frame: u64,
    pub total_frames: u64,
    pub error: String,
}

impl MergeJobSnapshot {
    pub fn to_json(&self) -> Value {
        json!({
            "@type": "recordingMergeProgress",
            "generation": self.generation,
            "jobId": self.job_id,
            "manifestPath": self.manifest_path,
            "outputPath": self.output_path,
            "format": self.format,
            "singleTrack": self.single_track,
            "state": self.state,
            "progress": self.progress,
            "currentMs": self.current_ms,
            "totalMs": self.total_ms,
            "currentFrame": self.current_frame,
            "totalFrames": self.total_frames,
            "error": self.error,
            "rawPreserved": true,
        })
    }
}

pub struct MergeControl {
    paused: AtomicBool,
    cancelled: AtomicBool,
    pause_mu: Mutex<()>,
    pause_cv: Condvar,
    snapshot: Mutex<MergeJobSnapshot>,
    last_emit: Mutex<Instant>,
    updates: Option<Updates>,
}

impl MergeControl {
    pub fn new(
        generation: u64,
        job_id: String,
        manifest_path: String,
        format: String,
        single_track: bool,
        updates: Option<Updates>,
    ) -> Arc<Self> {
        Arc::new(Self {
            paused: AtomicBool::new(false),
            cancelled: AtomicBool::new(false),
            pause_mu: Mutex::new(()),
            pause_cv: Condvar::new(),
            snapshot: Mutex::new(MergeJobSnapshot {
                generation,
                job_id,
                manifest_path,
                output_path: String::new(),
                format,
                single_track,
                state: "running".to_owned(),
                progress: 0.0,
                current_ms: 0,
                total_ms: 0,
                current_frame: 0,
                total_frames: 0,
                error: String::new(),
            }),
            last_emit: Mutex::new(Instant::now()),
            updates,
        })
    }

    pub fn snapshot(&self) -> MergeJobSnapshot {
        self.snapshot.lock().unwrap().clone()
    }

    pub fn is_terminal(&self) -> bool {
        let st = self.snapshot.lock().unwrap();
        matches!(st.state.as_str(), "completed" | "cancelled" | "failed")
    }

    pub fn set_output_and_totals(&self, output_path: String, total_ms: u64, total_frames: u64) {
        {
            let mut st = self.snapshot.lock().unwrap();
            st.output_path = output_path;
            st.total_ms = total_ms;
            st.total_frames = total_frames;
        }
        self.emit_now();
    }

    pub fn pause(&self) {
        if self.is_terminal() {
            return;
        }
        self.paused.store(true, Ordering::Release);
        {
            let mut st = self.snapshot.lock().unwrap();
            if st.state == "running" {
                st.state = "paused".to_owned();
            }
        }
        self.emit_now();
    }

    pub fn resume(&self) {
        if self.is_terminal() {
            return;
        }
        self.paused.store(false, Ordering::Release);
        {
            let mut st = self.snapshot.lock().unwrap();
            if st.state == "paused" {
                st.state = "running".to_owned();
            }
        }
        self.pause_cv.notify_all();
        self.emit_now();
    }

    pub fn cancel(&self) {
        if self.is_terminal() {
            return;
        }
        self.cancelled.store(true, Ordering::Release);
        self.paused.store(false, Ordering::Release);
        self.pause_cv.notify_all();
    }

    /// 每帧检查是否暂停或取消，并按 180ms 节流推送进度。
    pub fn checkpoint(
        &self,
        current_frame: u64,
        total_frames: u64,
        current_ms: u64,
        total_ms: u64,
    ) -> Result<(), &'static str> {
        if self.cancelled.load(Ordering::Acquire) {
            return Err("cancelled");
        }
        if self.paused.load(Ordering::Acquire) {
            let mut guard = self.pause_mu.lock().unwrap();
            while self.paused.load(Ordering::Acquire) && !self.cancelled.load(Ordering::Acquire) {
                guard = self.pause_cv.wait(guard).unwrap();
            }
            if self.cancelled.load(Ordering::Acquire) {
                return Err("cancelled");
            }
        }

        let frac = if total_frames == 0 {
            0.0
        } else {
            ((current_frame as f64) / (total_frames as f64)).clamp(0.0, 0.995)
        };
        let should_emit = {
            let mut st = self.snapshot.lock().unwrap();
            st.current_frame = current_frame;
            st.total_frames = total_frames;
            st.current_ms = current_ms;
            st.total_ms = total_ms;
            st.progress = frac;
            let mut last = self.last_emit.lock().unwrap();
            if last.elapsed().as_millis() >= 180 || current_frame <= 1 {
                *last = Instant::now();
                true
            } else {
                false
            }
        };
        if should_emit {
            self.emit_now();
        }
        Ok(())
    }

    pub fn mark_completed(&self, output_path: String, total_ms: u64, total_frames: u64) {
        {
            let mut st = self.snapshot.lock().unwrap();
            st.state = "completed".to_owned();
            st.output_path = output_path;
            st.current_ms = total_ms;
            st.total_ms = total_ms;
            st.current_frame = total_frames;
            st.total_frames = total_frames;
            st.progress = 1.0;
            st.error.clear();
        }
        self.emit_now();
    }

    pub fn mark_cancelled(&self) {
        {
            let mut st = self.snapshot.lock().unwrap();
            st.state = "cancelled".to_owned();
            st.error.clear();
        }
        self.emit_now();
    }

    pub fn mark_failed(&self, err: String) {
        {
            let mut st = self.snapshot.lock().unwrap();
            st.state = "failed".to_owned();
            st.error = err;
        }
        self.emit_now();
    }

    pub fn emit_now(&self) {
        if let Some(updates) = &self.updates {
            let payload = self.snapshot.lock().unwrap().to_json();
            socket::publish(updates, payload);
        }
    }
}
