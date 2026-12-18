#include "windows_camera.h"

#include <mfapi.h>
#include <mfidl.h>
#include <mfreadwrite.h>
#include <mferror.h>

#include <algorithm>
#include <cstring>

namespace {

std::string WideToUtf8Cam(const wchar_t* wide) {
  if (!wide || !*wide) return "";
  const int needed = WideCharToMultiByte(CP_UTF8, 0, wide, -1, nullptr, 0,
                                         nullptr, nullptr);
  if (needed <= 1) return "";
  std::string out(static_cast<size_t>(needed - 1), '\0');
  WideCharToMultiByte(CP_UTF8, 0, wide, -1, out.data(), needed, nullptr,
                      nullptr);
  return out;
}

template <typename T>
void SafeRelease(T*& ptr) {
  if (ptr) {
    ptr->Release();
    ptr = nullptr;
  }
}

void EnumVideoDevicesInternal(IMFActivate*** devices, UINT32* count) {
  *devices = nullptr;
  *count = 0;
  IMFAttributes* attrs = nullptr;
  if (FAILED(MFCreateAttributes(&attrs, 1))) return;
  if (SUCCEEDED(attrs->SetGUID(MF_DEVSOURCE_ATTRIBUTE_SOURCE_TYPE,
                               MF_DEVSOURCE_ATTRIBUTE_SOURCE_TYPE_VIDCAP_GUID))) {
    MFEnumDeviceSources(attrs, devices, count);
  }
  SafeRelease(attrs);
}

void FreeVideoDevicesInternal(IMFActivate** devices, UINT32 count) {
  if (!devices) return;
  for (UINT32 i = 0; i < count; ++i) {
    SafeRelease(devices[i]);
  }
  CoTaskMemFree(devices);
}

}  // namespace

WindowsCameraCapture::~WindowsCameraCapture() { Stop(); }

std::vector<WindowsCameraDeviceInfo> WindowsCameraCapture::ListDevices() {
  std::vector<WindowsCameraDeviceInfo> out;
  const HRESULT hr_co = CoInitializeEx(nullptr, COINIT_MULTITHREADED);
  const bool co_init = SUCCEEDED(hr_co);
  const bool mf_init = SUCCEEDED(MFStartup(MF_VERSION, MFSTARTUP_LITE));

  IMFActivate** devices = nullptr;
  UINT32 count = 0;
  EnumVideoDevicesInternal(&devices, &count);
  for (UINT32 i = 0; i < count; ++i) {
    wchar_t* friendly = nullptr;
    UINT32 len = 0;
    std::string name = "Camera " + std::to_string(i + 1);
    if (SUCCEEDED(devices[i]->GetAllocatedString(
            MF_DEVSOURCE_ATTRIBUTE_FRIENDLY_NAME, &friendly, &len)) &&
        friendly) {
      name = WideToUtf8Cam(friendly);
      CoTaskMemFree(friendly);
    }
    out.push_back(WindowsCameraDeviceInfo{static_cast<int>(i), std::move(name)});
  }
  FreeVideoDevicesInternal(devices, count);

  if (mf_init) MFShutdown();
  if (co_init) CoUninitialize();
  return out;
}

const FlutterDesktopPixelBuffer* WindowsCameraCapture::PixelBufferCallback(
    size_t /*width*/, size_t /*height*/, void* user_data) {
  auto* self = static_cast<WindowsCameraCapture*>(user_data);
  return self ? self->CopyPixelBuffer() : nullptr;
}

const FlutterDesktopPixelBuffer* WindowsCameraCapture::CopyPixelBuffer() {
  if (!running_.load()) return nullptr;
  std::lock_guard<std::mutex> lock(frame_mutex_);
  if (front_rgba_.empty() || width_ <= 0 || height_ <= 0) {
    return nullptr;
  }
  pixel_buffer_.buffer = front_rgba_.data();
  pixel_buffer_.width = static_cast<size_t>(width_);
  pixel_buffer_.height = static_cast<size_t>(height_);
  pixel_buffer_.release_callback = nullptr;
  pixel_buffer_.release_context = nullptr;
  return &pixel_buffer_;
}

WindowsCameraStartResult WindowsCameraCapture::Start(
    FlutterDesktopTextureRegistrarRef registrar, int device_index) {
  Stop();
  WindowsCameraStartResult res{};
  if (!registrar) {
    res.error = "纹理注册器不可用";
    return res;
  }

  const auto devices = ListDevices();
  res.device_count = static_cast<int>(devices.size());
  if (devices.empty()) {
    res.error = "未检测到可用摄像头";
    return res;
  }
  if (device_index < 0 || device_index >= res.device_count) {
    device_index = 0;
  }

  registrar_ = registrar;
  FlutterDesktopTextureInfo info{};
  info.type = kFlutterDesktopPixelBufferTexture;
  info.pixel_buffer_config.callback = &WindowsCameraCapture::PixelBufferCallback;
  info.pixel_buffer_config.user_data = this;
  texture_id_ = FlutterDesktopTextureRegistrarRegisterExternalTexture(
      registrar_, &info);
  if (texture_id_ < 0) {
    registrar_ = nullptr;
    res.error = "摄像头画面初始化失败";
    return res;
  }

  running_.store(true);
  worker_ = std::thread(&WindowsCameraCapture::CaptureLoop, this, device_index);

  // 短暂等待首帧尺寸就绪，避免界面初始比例跳动。
  for (int i = 0; i < 40; ++i) {
    {
      std::lock_guard<std::mutex> lock(frame_mutex_);
      if (width_ > 0 && height_ > 0) {
        res.width = width_;
        res.height = height_;
        break;
      }
    }
    if (!running_.load()) break;
    Sleep(25);
  }

  res.ok = true;
  res.texture_id = texture_id_;
  if (res.width <= 0 || res.height <= 0) {
    res.width = 640;
    res.height = 480;
  }
  return res;
}

WindowsCameraFrameCopy WindowsCameraCapture::CaptureLatestFrame() {
  WindowsCameraFrameCopy copy{};
  std::lock_guard<std::mutex> lock(frame_mutex_);
  if (front_rgba_.empty() || width_ <= 0 || height_ <= 0) return copy;
  copy.ok = true;
  copy.width = width_;
  copy.height = height_;
  copy.rgba = front_rgba_;
  return copy;
}

void WindowsCameraCapture::Stop() {
  running_.store(false);
  if (worker_.joinable()) {
    worker_.join();
  }
  if (registrar_ && texture_id_ >= 0) {
    FlutterDesktopTextureRegistrarUnregisterExternalTexture(
        registrar_, texture_id_, nullptr, nullptr);
  }
  texture_id_ = -1;
  registrar_ = nullptr;
  std::lock_guard<std::mutex> lock(frame_mutex_);
  front_rgba_.clear();
  back_rgba_.clear();
  width_ = 0;
  height_ = 0;
}

void WindowsCameraCapture::CaptureLoop(int device_index) {
  const HRESULT hr_co = CoInitializeEx(nullptr, COINIT_MULTITHREADED);
  const bool co_init = SUCCEEDED(hr_co);
  const bool mf_init = SUCCEEDED(MFStartup(MF_VERSION, MFSTARTUP_LITE));

  IMFActivate** devices = nullptr;
  UINT32 count = 0;
  IMFMediaSource* source = nullptr;
  IMFSourceReader* reader = nullptr;
  IMFAttributes* reader_attrs = nullptr;
  IMFMediaType* out_type = nullptr;
  IMFMediaType* current_type = nullptr;

  if (mf_init) {
    EnumVideoDevicesInternal(&devices, &count);
    if (count > 0 && device_index >= 0 &&
        static_cast<UINT32>(device_index) < count) {
      if (SUCCEEDED(devices[device_index]->ActivateObject(
              IID_PPV_ARGS(&source))) &&
          source) {
        MFCreateAttributes(&reader_attrs, 2);
        if (reader_attrs) {
          reader_attrs->SetUINT32(MF_SOURCE_READER_ENABLE_VIDEO_PROCESSING,
                                  TRUE);
          reader_attrs->SetUINT32(MF_READWRITE_ENABLE_HARDWARE_TRANSFORMS,
                                  TRUE);
        }
        if (SUCCEEDED(MFCreateSourceReaderFromMediaSource(
                source, reader_attrs, &reader)) &&
            reader) {
          if (SUCCEEDED(MFCreateMediaType(&out_type)) && out_type) {
            out_type->SetGUID(MF_MT_MAJOR_TYPE, MFMediaType_Video);
            out_type->SetGUID(MF_MT_SUBTYPE, MFVideoFormat_RGB32);
            reader->SetCurrentMediaType(
                static_cast<DWORD>(MF_SOURCE_READER_FIRST_VIDEO_STREAM),
                nullptr, out_type);
          }

          UINT32 w = 640, h = 480;
          LONG stride = 0;
          if (SUCCEEDED(reader->GetCurrentMediaType(
                  static_cast<DWORD>(MF_SOURCE_READER_FIRST_VIDEO_STREAM),
                  &current_type)) &&
              current_type) {
            MFGetAttributeSize(current_type, MF_MT_FRAME_SIZE, &w, &h);
            UINT32 raw_stride = 0;
            if (SUCCEEDED(current_type->GetUINT32(MF_MT_DEFAULT_STRIDE,
                                                  &raw_stride))) {
              stride = static_cast<LONG>(raw_stride);
            }
          }
          if (stride == 0) {
            stride = static_cast<LONG>(w * 4);
          }

          while (running_.load()) {
            DWORD stream_index = 0;
            DWORD flags = 0;
            LONGLONG timestamp = 0;
            IMFSample* sample = nullptr;
            const HRESULT hr = reader->ReadSample(
                static_cast<DWORD>(MF_SOURCE_READER_FIRST_VIDEO_STREAM), 0,
                &stream_index, &flags, &timestamp, &sample);
            if (FAILED(hr) || (flags & MF_SOURCE_READERF_ENDOFSTREAM)) {
              SafeRelease(sample);
              break;
            }
            if (!sample) {
              Sleep(5);
              continue;
            }

            IMFMediaBuffer* buf = nullptr;
            if (SUCCEEDED(sample->ConvertToContiguousBuffer(&buf)) && buf) {
              BYTE* raw = nullptr;
              DWORD max_len = 0, cur_len = 0;
              if (SUCCEEDED(buf->Lock(&raw, &max_len, &cur_len)) && raw &&
                  w > 0 && h > 0) {
                const bool bottom_up = stride < 0;
                const size_t abs_stride =
                    static_cast<size_t>(bottom_up ? -stride : stride);
                const size_t needed = static_cast<size_t>(w) * h * 4;
                if (abs_stride >= static_cast<size_t>(w) * 4 &&
                    cur_len >= abs_stride * h) {
                  back_rgba_.resize(needed);
                  for (UINT32 y = 0; y < h; ++y) {
                    const UINT32 src_y = bottom_up ? (h - 1 - y) : y;
                    const BYTE* src = raw + static_cast<size_t>(src_y) * abs_stride;
                    uint8_t* dst =
                        back_rgba_.data() + static_cast<size_t>(y) * w * 4;
                    for (UINT32 x = 0; x < w; ++x) {
                      // Media Foundation RGB32 在小端内存为 B, G, R, X -> Flutter RGBA
                      dst[x * 4 + 0] = src[x * 4 + 2];
                      dst[x * 4 + 1] = src[x * 4 + 1];
                      dst[x * 4 + 2] = src[x * 4 + 0];
                      dst[x * 4 + 3] = 255;
                    }
                  }
                  {
                    std::lock_guard<std::mutex> lock(frame_mutex_);
                    width_ = static_cast<int>(w);
                    height_ = static_cast<int>(h);
                    front_rgba_.swap(back_rgba_);
                  }
                  if (registrar_ && texture_id_ >= 0 && running_.load()) {
                    FlutterDesktopTextureRegistrarMarkExternalTextureFrameAvailable(registrar_, texture_id_);
                  }
                }
                buf->Unlock();
              }
              SafeRelease(buf);
            }
            SafeRelease(sample);
          }
        }
      }
    }
    FreeVideoDevicesInternal(devices, count);
  }

  SafeRelease(current_type);
  SafeRelease(out_type);
  SafeRelease(reader);
  SafeRelease(reader_attrs);
  if (source) {
    source->Shutdown();
    SafeRelease(source);
  }
  if (mf_init) MFShutdown();
  if (co_init) CoUninitialize();
  running_.store(false);
}
