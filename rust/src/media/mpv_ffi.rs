//! 直接通过动态符号加载接入应用随包分发的裁剪版 libmpv（零 bindgen 跨平台依赖，兼容全平台桌面与移动端）。
use libloading::{Library, Symbol};
use serde_json::{Value, json};
use std::{
    ffi::{CStr, CString},
    os::raw::{c_char, c_int, c_ulong, c_void},
    sync::OnceLock,
};

#[repr(C)]
struct MpvHandle {
    _private: [u8; 0],
}

type FnClientApiVersion = unsafe extern "C" fn() -> c_ulong;
type FnCreate = unsafe extern "C" fn() -> *mut MpvHandle;
type FnSetOptionString =
    unsafe extern "C" fn(*mut MpvHandle, *const c_char, *const c_char) -> c_int;
type FnInitialize = unsafe extern "C" fn(*mut MpvHandle) -> c_int;
type FnGetPropertyString = unsafe extern "C" fn(*mut MpvHandle, *const c_char) -> *mut c_char;
type FnFree = unsafe extern "C" fn(*mut c_void);
type FnTerminateDestroy = unsafe extern "C" fn(*mut MpvHandle);

/// 运行时探测到的 libmpv 与内置 FFmpeg 能力摘要。
#[derive(Clone, Debug, Default)]
pub struct MpvRuntimeInfo {
    pub available: bool,
    pub library_path: String,
    pub api_version: String,
    pub ffmpeg_version: String,
}

impl MpvRuntimeInfo {
    pub fn to_json(&self) -> Value {
        json!({
            "available": self.available,
            "libraryPath": self.library_path,
            "apiVersion": self.api_version,
            "ffmpegVersion": self.ffmpeg_version,
        })
    }
}

static MPV_INFO: OnceLock<MpvRuntimeInfo> = OnceLock::new();

fn candidate_library_paths() -> Vec<String> {
    let mut list = Vec::new();
    if let Ok(exe) = std::env::current_exe()
        && let Some(dir) = exe.parent()
    {
        #[cfg(target_os = "windows")]
        for name in ["libmpv-2.dll", "mpv-2.dll", "mpv-1.dll"] {
            let p = dir.join(name);
            if p.exists() {
                list.push(p.to_string_lossy().to_string());
            }
        }
        #[cfg(target_os = "linux")]
        for name in ["libmpv.so.2", "libmpv.so", "lib/libmpv.so.2"] {
            let p = dir.join(name);
            if p.exists() {
                list.push(p.to_string_lossy().to_string());
            }
        }
        #[cfg(target_os = "macos")]
        {
            for rel in [
                "../Frameworks/Mpv.framework/Mpv",
                "../Frameworks/libmpv.2.dylib",
                "../Frameworks/libmpv.dylib",
            ] {
                let p: PathBuf = dir.join(rel);
                if p.exists() {
                    list.push(p.to_string_lossy().to_string());
                }
            }
        }
    }

    #[cfg(target_os = "windows")]
    list.extend(["libmpv-2.dll".into(), "mpv-2.dll".into()]);
    #[cfg(target_os = "android")]
    list.extend(["libmpv.so".into()]);
    #[cfg(target_os = "linux")]
    list.extend([
        "libmpv.so.2".into(),
        "libmpv.so.1".into(),
        "libmpv.so".into(),
    ]);
    #[cfg(any(target_os = "macos", target_os = "ios"))]
    list.extend([
        "Mpv.framework/Mpv".into(),
        "libmpv.2.dylib".into(),
        "libmpv.dylib".into(),
    ]);
    list
}

/// 探测当前进程可加载的 libmpv 动态库，并读取其 API 版本与内置 FFmpeg 版本。
pub fn probe_mpv_runtime() -> &'static MpvRuntimeInfo {
    MPV_INFO.get_or_init(|| {
        for candidate in candidate_library_paths() {
            let lib = unsafe { Library::new(&candidate) };
            let Ok(lib) = lib else { continue };
            let mut info = MpvRuntimeInfo {
                available: true,
                library_path: candidate,
                api_version: String::new(),
                ffmpeg_version: String::new(),
            };
            unsafe {
                if let Ok(ver_fn) = lib.get::<Symbol<'_, FnClientApiVersion>>(b"mpv_client_api_version\0") {
                    let v = ver_fn();
                    info.api_version = format!("{}.{}", v >> 16, v & 0xffff);
                }
                if let (Ok(create), Ok(set_opt), Ok(init), Ok(get_prop), Ok(free_fn), Ok(destroy)) = (
                    lib.get::<Symbol<'_, FnCreate>>(b"mpv_create\0"),
                    lib.get::<Symbol<'_, FnSetOptionString>>(b"mpv_set_option_string\0"),
                    lib.get::<Symbol<'_, FnInitialize>>(b"mpv_initialize\0"),
                    lib.get::<Symbol<'_, FnGetPropertyString>>(b"mpv_get_property_string\0"),
                    lib.get::<Symbol<'_, FnFree>>(b"mpv_free\0"),
                    lib.get::<Symbol<'_, FnTerminateDestroy>>(b"mpv_terminate_destroy\0"),
                ) {
                    let ctx = create();
                    if !ctx.is_null() {
                        if let (Ok(k), Ok(v)) = (CString::new("vo"), CString::new("null")) {
                            let _ = set_opt(ctx, k.as_ptr(), v.as_ptr());
                        }
                        if let (Ok(k), Ok(v)) = (CString::new("ao"), CString::new("null")) {
                            let _ = set_opt(ctx, k.as_ptr(), v.as_ptr());
                        }
                        if init(ctx) >= 0
                            && let Ok(prop) = CString::new("ffmpeg-version")
                        {
                            let ptr = get_prop(ctx, prop.as_ptr());
                            if !ptr.is_null() {
                                info.ffmpeg_version = CStr::from_ptr(ptr).to_string_lossy().into_owned();
                                free_fn(ptr as *mut c_void);
                            }
                        }
                        destroy(ctx);
                    }
                }
            }
            return info;
        }
        MpvRuntimeInfo::default()
    })
}
