#ifndef RUNNER_RTMP_VIDEO_DECODER_H_
#define RUNNER_RTMP_VIDEO_DECODER_H_

#include <windows.h>
#include <mfapi.h>
#include <mfidl.h>
#include <mftransform.h>
#include <mferror.h>
#include <codecapi.h>
#include <wmcodecdsp.h>

#include <algorithm>
#include <cstdint>
#include <cstring>
#include <thread>
#include <vector>

namespace rtmp_detail {

// 预计算 BT.601 NV12 -> BGRA 整型查表，减少 1080p60 单帧 CPU 耗时。
struct Nv12Lut {
  int y_tab[256];
  int u_b[256];
  int u_g[256];
  int v_g[256];
  int v_r[256];
  Nv12Lut() {
    for (int i = 0; i < 256; ++i) {
      y_tab[i] = 298 * (i - 16) + 128;
      const int u = i - 128;
      const int v = i - 128;
      u_b[i] = 516 * u;
      u_g[i] = -100 * u;
      v_g[i] = -208 * v;
      v_r[i] = 409 * v;
    }
  }
};

inline const Nv12Lut& GetNv12Lut() {
  static const Nv12Lut kLut;
  return kLut;
}

inline uint8_t ClampByte(int v) {
  return static_cast<uint8_t>(v < 0 ? 0 : (v > 255 ? 255 : v));
}

inline void ConvertNv12Rows(const uint8_t* y_plane, const uint8_t* uv_plane,
                            uint32_t stride, uint32_t w, uint32_t y_start,
                            uint32_t y_end, uint8_t* dst) {
  const auto& lut = GetNv12Lut();
  for (uint32_t y = y_start; y < y_end; ++y) {
    const uint8_t* y_row = y_plane + static_cast<size_t>(y) * stride;
    const uint8_t* uv_row = uv_plane + static_cast<size_t>(y >> 1) * stride;
    uint8_t* d_row = dst + static_cast<size_t>(y) * w * 4;
    uint32_t x = 0;
    const uint32_t w_even = w & ~1u;
    for (; x < w_even; x += 2) {
      const uint8_t u = uv_row[x];
      const uint8_t v = uv_row[x + 1];
      const int ub = lut.u_b[u];
      const int uvg = lut.u_g[u] + lut.v_g[v];
      const int vr = lut.v_r[v];

      const int c0 = lut.y_tab[y_row[x]];
      d_row[x * 4 + 0] = ClampByte((c0 + ub) >> 8);
      d_row[x * 4 + 1] = ClampByte((c0 + uvg) >> 8);
      d_row[x * 4 + 2] = ClampByte((c0 + vr) >> 8);
      d_row[x * 4 + 3] = 255;

      const int c1 = lut.y_tab[y_row[x + 1]];
      d_row[x * 4 + 4] = ClampByte((c1 + ub) >> 8);
      d_row[x * 4 + 5] = ClampByte((c1 + uvg) >> 8);
      d_row[x * 4 + 6] = ClampByte((c1 + vr) >> 8);
      d_row[x * 4 + 7] = 255;
    }
    if (x < w) {
      const uint8_t u = uv_row[x & ~1u];
      const uint8_t v = uv_row[(x & ~1u) + 1];
      const int c = lut.y_tab[y_row[x]];
      d_row[x * 4 + 0] = ClampByte((c + lut.u_b[u]) >> 8);
      d_row[x * 4 + 1] = ClampByte((c + lut.u_g[u] + lut.v_g[v]) >> 8);
      d_row[x * 4 + 2] = ClampByte((c + lut.v_r[v]) >> 8);
      d_row[x * 4 + 3] = 255;
    }
  }
}

// Windows Media Foundation 原生 H.264 / HEVC(H.265) 硬件低延迟解码器。
class MfVideoDecoder {
 public:
  MfVideoDecoder() = default;
  ~MfVideoDecoder() { Shutdown(); }

  bool EnsureInitialized(uint8_t codec_kind, uint32_t hint_w, uint32_t hint_h) {
    if (mft_ && active_codec_kind_ == codec_kind) return true;
    ResetTransform();
    if (!com_init_) {
      CoInitializeEx(nullptr, COINIT_MULTITHREADED);
      com_init_ = true;
    }
    if (!mf_started_) {
      if (FAILED(MFStartup(MF_VERSION, MFSTARTUP_LITE))) return false;
      mf_started_ = true;
    }

    const bool is_hevc = (codec_kind == 4);
    HRESULT hr = E_FAIL;
    if (!is_hevc) {
      hr = CoCreateInstance(CLSID_CMSH264DecoderMFT, nullptr,
                            CLSCTX_INPROC_SERVER, IID_PPV_ARGS(&mft_));
    } else {
      MFT_REGISTER_TYPE_INFO in_info{MFMediaType_Video, MFVideoFormat_HEVC};
      IMFActivate** activates = nullptr;
      UINT32 count = 0;
      const UINT32 flags =
          MFT_ENUM_FLAG_HARDWARE | MFT_ENUM_FLAG_SYNCMFT |
          MFT_ENUM_FLAG_ASYNCMFT | MFT_ENUM_FLAG_SORTANDFILTER;
      if (SUCCEEDED(MFTEnumEx(MFT_CATEGORY_VIDEO_DECODER, flags, &in_info,
                              nullptr, &activates, &count)) &&
          activates) {
        for (UINT32 i = 0; i < count && !mft_; ++i) {
          IMFTransform* cand = nullptr;
          if (SUCCEEDED(activates[i]->ActivateObject(IID_PPV_ARGS(&cand))) &&
              cand) {
            IMFAttributes* attrs = nullptr;
            if (SUCCEEDED(cand->GetAttributes(&attrs)) && attrs) {
              UINT32 is_async = 0;
              if (SUCCEEDED(attrs->GetUINT32(MF_TRANSFORM_ASYNC, &is_async)) &&
                  is_async) {
                attrs->SetUINT32(MF_TRANSFORM_ASYNC_UNLOCK, TRUE);
              }
              attrs->Release();
            }
            mft_ = cand;
            hr = S_OK;
          }
        }
        for (UINT32 i = 0; i < count; ++i) activates[i]->Release();
        CoTaskMemFree(activates);
      }
    }
    if (FAILED(hr) || !mft_) {
      ResetTransform();
      return false;
    }

    IMFAttributes* attrs = nullptr;
    if (SUCCEEDED(mft_->GetAttributes(&attrs)) && attrs) {
      attrs->SetUINT32(CODECAPI_AVLowLatencyMode, TRUE);
      attrs->Release();
    }

    IMFMediaType* in_type = nullptr;
    hr = MFCreateMediaType(&in_type);
    if (SUCCEEDED(hr) && in_type) {
      in_type->SetGUID(MF_MT_MAJOR_TYPE, MFMediaType_Video);
      in_type->SetGUID(MF_MT_SUBTYPE,
                       is_hevc ? MFVideoFormat_HEVC : MFVideoFormat_H264);
      if (hint_w >= 16 && hint_h >= 16) {
        MFSetAttributeSize(in_type, MF_MT_FRAME_SIZE, hint_w, hint_h);
      }
      hr = mft_->SetInputType(0, in_type, 0);
      in_type->Release();
    }
    if (FAILED(hr)) {
      ResetTransform();
      return false;
    }

    // 首帧参数集尚未到达时允许延后至 MF_E_TRANSFORM_STREAM_CHANGE 再协商输出格式。
    output_configured_ = SelectNv12OutputType();
    mft_->ProcessMessage(MFT_MESSAGE_NOTIFY_BEGIN_STREAMING, 0);
    mft_->ProcessMessage(MFT_MESSAGE_NOTIFY_START_OF_STREAM, 0);
    active_codec_kind_ = codec_kind;
    return true;
  }

  bool Decode(uint8_t codec_kind, const uint8_t* annex_b, size_t len,
              uint32_t hint_w, uint32_t hint_h, bool keyframe, uint32_t* out_w,
              uint32_t* out_h, std::vector<uint8_t>* out_bgra) {
    if (!annex_b || len == 0) return false;
    if (!EnsureInitialized(codec_kind, hint_w, hint_h)) return false;

    IMFMediaBuffer* buf = nullptr;
    if (FAILED(MFCreateMemoryBuffer(static_cast<DWORD>(len), &buf)) || !buf) {
      return false;
    }
    BYTE* dst = nullptr;
    if (SUCCEEDED(buf->Lock(&dst, nullptr, nullptr)) && dst) {
      std::memcpy(dst, annex_b, len);
      buf->Unlock();
      buf->SetCurrentLength(static_cast<DWORD>(len));
    } else {
      buf->Release();
      return false;
    }
    IMFSample* sample = nullptr;
    if (FAILED(MFCreateSample(&sample)) || !sample) {
      buf->Release();
      return false;
    }
    sample->AddBuffer(buf);
    buf->Release();
    sample->SetSampleTime(pts_100ns_);
    pts_100ns_ += 166667;
    if (keyframe) {
      sample->SetUINT32(MFSampleExtension_CleanPoint, TRUE);
    }

    auto drain_outputs = [&](bool* produced) {
      for (int iter = 0; iter < 8; ++iter) {
        if (!output_configured_) {
          output_configured_ = SelectNv12OutputType();
        }
        MFT_OUTPUT_STREAM_INFO info{};
        if (FAILED(mft_->GetOutputStreamInfo(0, &info))) break;
        const bool mft_provides =
            (info.dwFlags & (MFT_OUTPUT_STREAM_PROVIDES_SAMPLES |
                             MFT_OUTPUT_STREAM_CAN_PROVIDE_SAMPLES)) != 0;
        MFT_OUTPUT_DATA_BUFFER out_buf{};
        out_buf.dwStreamID = 0;
        IMFSample* out_sample = nullptr;
        if (!mft_provides) {
          if (FAILED(MFCreateSample(&out_sample)) || !out_sample) break;
          IMFMediaBuffer* ob = nullptr;
          const size_t est = std::max<size_t>(
              static_cast<size_t>(alloc_w_) * alloc_h_ * 3 / 2,
              1920u * 1088u * 3u / 2u);
          const DWORD need =
              std::max<DWORD>(info.cbSize, static_cast<DWORD>(est));
          if (FAILED(MFCreateMemoryBuffer(need, &ob)) || !ob) {
            out_sample->Release();
            break;
          }
          out_sample->AddBuffer(ob);
          ob->Release();
          out_buf.pSample = out_sample;
        }

        DWORD status = 0;
        HRESULT ohr = mft_->ProcessOutput(0, 1, &out_buf, &status);
        if (out_buf.pEvents) out_buf.pEvents->Release();

        if (ohr == MF_E_TRANSFORM_STREAM_CHANGE) {
          if (out_sample) out_sample->Release();
          output_configured_ = SelectNv12OutputType();
          if (!output_configured_) break;
          continue;
        }
        if (ohr == MF_E_TRANSFORM_NEED_MORE_INPUT || FAILED(ohr)) {
          if (out_sample) out_sample->Release();
          break;
        }
        IMFSample* got = out_buf.pSample;
        if (got) {
          if (ConvertNv12SampleToBgra(got, out_w, out_h, out_bgra)) {
            *produced = true;
          }
          got->Release();
        }
      }
    };

    bool produced = false;
    HRESULT hr = mft_->ProcessInput(0, sample, 0);
    if (hr == MF_E_NOTACCEPTING) {
      drain_outputs(&produced);
      hr = mft_->ProcessInput(0, sample, 0);
    }
    sample->Release();
    if (FAILED(hr) && hr != MF_E_NOTACCEPTING) {
      return produced;
    }
    drain_outputs(&produced);
    return produced;
  }

  void ResetTransform() {
    if (mft_) {
      mft_->ProcessMessage(MFT_MESSAGE_NOTIFY_END_OF_STREAM, 0);
      mft_->Release();
      mft_ = nullptr;
    }
    active_codec_kind_ = 0;
    output_configured_ = false;
    alloc_w_ = 0;
    alloc_h_ = 0;
    out_w_ = 0;
    out_h_ = 0;
    stride_ = 0;
  }

  void Shutdown() {
    ResetTransform();
    if (mf_started_) {
      MFShutdown();
      mf_started_ = false;
    }
    if (com_init_) {
      CoUninitialize();
      com_init_ = false;
    }
  }

 private:
  bool SelectNv12OutputType() {
    for (DWORD i = 0;; ++i) {
      IMFMediaType* mt = nullptr;
      HRESULT hr = mft_->GetOutputAvailableType(0, i, &mt);
      if (FAILED(hr) || !mt) break;
      GUID sub{};
      if (SUCCEEDED(mt->GetGUID(MF_MT_SUBTYPE, &sub)) &&
          sub == MFVideoFormat_NV12) {
        hr = mft_->SetOutputType(0, mt, 0);
        if (SUCCEEDED(hr)) {
          UpdateOutputGeometry(mt);
          mt->Release();
          return true;
        }
      }
      mt->Release();
    }
    return false;
  }

  void UpdateOutputGeometry(IMFMediaType* mt) {
    UINT32 w = 0, h = 0;
    if (SUCCEEDED(MFGetAttributeSize(mt, MF_MT_FRAME_SIZE, &w, &h)) && w > 0 &&
        h > 0) {
      alloc_w_ = w;
      alloc_h_ = h;
      out_w_ = w;
      out_h_ = h;
    }
    MFVideoArea area{};
    UINT32 blob_len = 0;
    if (SUCCEEDED(mt->GetBlob(MF_MT_MINIMUM_DISPLAY_APERTURE,
                              reinterpret_cast<UINT8*>(&area), sizeof(area),
                              &blob_len)) &&
        blob_len == sizeof(area) && area.Area.cx > 0 && area.Area.cy > 0) {
      out_w_ = std::min<uint32_t>(alloc_w_, static_cast<uint32_t>(area.Area.cx));
      out_h_ = std::min<uint32_t>(alloc_h_, static_cast<uint32_t>(area.Area.cy));
    }
    UINT32 raw_stride = 0;
    if (SUCCEEDED(mt->GetUINT32(MF_MT_DEFAULT_STRIDE, &raw_stride)) &&
        raw_stride > 0) {
      stride_ = static_cast<uint32_t>(
          std::abs(static_cast<int32_t>(raw_stride)));
    } else {
      stride_ = alloc_w_;
    }
  }

  bool ConvertNv12SampleToBgra(IMFSample* sample, uint32_t* out_w,
                               uint32_t* out_h,
                               std::vector<uint8_t>* out_bgra) {
    IMFMediaType* cur = nullptr;
    if (SUCCEEDED(mft_->GetOutputCurrentType(0, &cur)) && cur) {
      UpdateOutputGeometry(cur);
      cur->Release();
    }
    if (out_w_ == 0 || out_h_ == 0 || alloc_w_ == 0 || alloc_h_ == 0) {
      return false;
    }

    IMFMediaBuffer* buf = nullptr;
    if (FAILED(sample->ConvertToContiguousBuffer(&buf)) || !buf) return false;

    const uint32_t w = out_w_;
    const uint32_t h = out_h_;
    const uint8_t* y_plane = nullptr;
    const uint8_t* uv_plane = nullptr;
    uint32_t stride = std::max<uint32_t>(stride_, alloc_w_);

    IMF2DBuffer* buf2d = nullptr;
    BYTE* scanline0 = nullptr;
    LONG pitch = 0;
    bool locked_2d = false;
    BYTE* raw_data = nullptr;
    DWORD cur_len = 0;

    if (SUCCEEDED(buf->QueryInterface(IID_PPV_ARGS(&buf2d))) && buf2d) {
      if (SUCCEEDED(buf2d->Lock2D(&scanline0, &pitch)) && scanline0 &&
          pitch > 0) {
        locked_2d = true;
        stride = static_cast<uint32_t>(pitch);
        DWORD total_2d = 0;
        buf2d->GetContiguousLength(&total_2d);
        const uint32_t plane_h =
            (total_2d == 0 ||
             total_2d >= static_cast<DWORD>(stride) * alloc_h_ * 3 / 2)
                ? alloc_h_
                : h;
        y_plane = scanline0;
        uv_plane = scanline0 + static_cast<size_t>(stride) * plane_h;
      } else {
        buf2d->Release();
        buf2d = nullptr;
      }
    }

    if (!locked_2d) {
      if (FAILED(buf->Lock(&raw_data, nullptr, &cur_len)) || !raw_data) {
        buf->Release();
        return false;
      }
      // 同时兼容 1088 宏块对齐面与 1080 紧凑面，修复 1080p 画面被误拒的问题。
      const size_t padded_need =
          static_cast<size_t>(stride) * alloc_h_ +
          static_cast<size_t>(stride) * (alloc_h_ / 2);
      const size_t tight_need =
          static_cast<size_t>(stride) * h +
          static_cast<size_t>(stride) * ((h + 1) / 2);
      uint32_t plane_h = alloc_h_;
      if (cur_len >= padded_need) {
        plane_h = alloc_h_;
      } else if (cur_len >= tight_need) {
        plane_h = h;
      } else {
        const size_t min_need =
            static_cast<size_t>(w) * h + static_cast<size_t>(w) * ((h + 1) / 2);
        if (cur_len < min_need) {
          buf->Unlock();
          buf->Release();
          return false;
        }
        stride = w;
        plane_h = h;
      }
      y_plane = raw_data;
      uv_plane = raw_data + static_cast<size_t>(stride) * plane_h;
    }

    out_bgra->resize(static_cast<size_t>(w) * h * 4);
    uint8_t* dst = out_bgra->data();

    if (h >= 720) {
      const uint32_t mid = (h / 2) & ~1u;
      std::thread worker(ConvertNv12Rows, y_plane, uv_plane, stride, w, mid, h,
                         dst);
      ConvertNv12Rows(y_plane, uv_plane, stride, w, 0, mid, dst);
      worker.join();
    } else {
      ConvertNv12Rows(y_plane, uv_plane, stride, w, 0, h, dst);
    }

    if (locked_2d) {
      buf2d->Unlock2D();
      buf2d->Release();
    } else {
      buf->Unlock();
    }
    buf->Release();
    *out_w = w;
    *out_h = h;
    return true;
  }

  bool com_init_ = false;
  bool mf_started_ = false;
  bool output_configured_ = false;
  uint8_t active_codec_kind_ = 0;
  IMFTransform* mft_ = nullptr;
  uint32_t alloc_w_ = 0;
  uint32_t alloc_h_ = 0;
  uint32_t out_w_ = 0;
  uint32_t out_h_ = 0;
  uint32_t stride_ = 0;
  LONGLONG pts_100ns_ = 0;
};

}  // namespace rtmp_detail

#endif  // RUNNER_RTMP_VIDEO_DECODER_H_
