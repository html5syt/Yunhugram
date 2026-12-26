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
#include <vector>

namespace rtmp_detail {

// 平面 I420 视频帧（直接送入 libwebrtc RTCVideoFrame::Create，无需 BGRA 色彩空间转换）。
struct I420Frame {
  uint32_t width = 0;
  uint32_t height = 0;
  std::vector<uint8_t> y;
  std::vector<uint8_t> u;
  std::vector<uint8_t> v;
};

// Windows Media Foundation 原生 H.264 / HEVC(H.265) 硬件低延迟解码器，直接输出 I420 平面帧。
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
          MFT_ENUM_FLAG_SYNCMFT | MFT_ENUM_FLAG_LOCALMFT |
          MFT_ENUM_FLAG_SORTANDFILTER;
      if (SUCCEEDED(MFTEnumEx(MFT_CATEGORY_VIDEO_DECODER, flags, &in_info,
                              nullptr, &activates, &count)) &&
          activates) {
        for (UINT32 i = 0; i < count && !mft_; ++i) {
          IMFTransform* cand = nullptr;
          if (SUCCEEDED(activates[i]->ActivateObject(IID_PPV_ARGS(&cand))) &&
              cand) {
            UINT32 is_async = 0;
            IMFAttributes* attrs = nullptr;
            if (SUCCEEDED(cand->GetAttributes(&attrs)) && attrs) {
              attrs->GetUINT32(MF_TRANSFORM_ASYNC, &is_async);
              attrs->Release();
            }
            if (is_async != 0) {
              cand->Release();
              continue;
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
      in_type->SetUINT32(MF_MT_INTERLACE_MODE, MFVideoInterlace_Progressive);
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

    output_configured_ = SelectOutputType();
    mft_->ProcessMessage(MFT_MESSAGE_NOTIFY_BEGIN_STREAMING, 0);
    mft_->ProcessMessage(MFT_MESSAGE_NOTIFY_START_OF_STREAM, 0);
    active_codec_kind_ = codec_kind;
    return true;
  }

  bool Decode(uint8_t codec_kind, const uint8_t* annex_b, size_t len,
              uint32_t hint_w, uint32_t hint_h, bool keyframe,
              I420Frame* out_frame) {
    if (!annex_b || len == 0 || !out_frame) return false;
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
          output_configured_ = SelectOutputType();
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
          output_configured_ = SelectOutputType();
          if (!output_configured_) break;
          continue;
        }
        if (ohr == MF_E_TRANSFORM_NEED_MORE_INPUT || FAILED(ohr)) {
          if (out_sample) out_sample->Release();
          break;
        }
        IMFSample* got = out_buf.pSample;
        if (got) {
          if (ExtractSampleToI420(got, out_frame)) {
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
    output_is_i420_ = false;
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
  bool SelectOutputType() {
    // 优先选择 I420/IYUV（零拆分拷贝），其次选择 NV12（快速 UV 解交错）。
    const GUID preferred[3] = {MFVideoFormat_I420, MFVideoFormat_IYUV,
                               MFVideoFormat_NV12};
    for (int pass = 0; pass < 3; ++pass) {
      for (DWORD i = 0;; ++i) {
        IMFMediaType* mt = nullptr;
        HRESULT hr = mft_->GetOutputAvailableType(0, i, &mt);
        if (FAILED(hr) || !mt) break;
        GUID sub{};
        if (SUCCEEDED(mt->GetGUID(MF_MT_SUBTYPE, &sub)) &&
            sub == preferred[pass]) {
          hr = mft_->SetOutputType(0, mt, 0);
          if (SUCCEEDED(hr)) {
            output_is_i420_ = (pass < 2);
            UpdateOutputGeometry(mt);
            mt->Release();
            return true;
          }
        }
        mt->Release();
      }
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

  bool ExtractSampleToI420(IMFSample* sample, I420Frame* out_frame) {
    IMFMediaType* cur = nullptr;
    if (SUCCEEDED(mft_->GetOutputCurrentType(0, &cur)) && cur) {
      UpdateOutputGeometry(cur);
      cur->Release();
    }
    if (out_w_ < 2 || out_h_ < 2 || alloc_w_ == 0 || alloc_h_ == 0) {
      return false;
    }

    IMFMediaBuffer* buf = nullptr;
    if (FAILED(sample->ConvertToContiguousBuffer(&buf)) || !buf) return false;

    const uint32_t w = out_w_ & ~1u;
    const uint32_t h = out_h_ & ~1u;
    const uint32_t cw = w / 2;
    const uint32_t ch = h / 2;

    uint32_t stride = std::max<uint32_t>(stride_, alloc_w_);
    const uint8_t* base_ptr = nullptr;
    uint32_t plane_h = alloc_h_;

    IMF2DBuffer* buf2d = nullptr;
    BYTE* scanline0 = nullptr;
    LONG pitch = 0;
    bool locked_2d = false;
    BYTE* raw_data = nullptr;
    DWORD cur_len = 0;

    if (SUCCEEDED(buf->QueryInterface(IID_PPV_ARGS(&buf2d))) && buf2d) {
      if (SUCCEEDED(buf2d->Lock2D(&scanline0, &pitch)) && scanline0 &&
          pitch >= static_cast<LONG>(w)) {
        locked_2d = true;
        stride = static_cast<uint32_t>(pitch);
        DWORD total_2d = 0;
        buf2d->GetContiguousLength(&total_2d);
        const size_t padded_need =
            static_cast<size_t>(stride) * alloc_h_ +
            static_cast<size_t>(stride) * (alloc_h_ / 2);
        const size_t tight_need =
            static_cast<size_t>(stride) * h +
            static_cast<size_t>(stride) * ch;
        if (total_2d == 0 || total_2d >= padded_need) {
          plane_h = alloc_h_;
        } else if (total_2d >= tight_need) {
          plane_h = h;
        } else {
          buf2d->Unlock2D();
          buf2d->Release();
          buf->Release();
          return false;
        }
        base_ptr = scanline0;
      } else {
        if (scanline0) buf2d->Unlock2D();
        buf2d->Release();
        buf2d = nullptr;
      }
    }

    if (!locked_2d) {
      if (FAILED(buf->Lock(&raw_data, nullptr, &cur_len)) || !raw_data) {
        buf->Release();
        return false;
      }
      const size_t padded_need =
          static_cast<size_t>(stride) * alloc_h_ +
          static_cast<size_t>(stride) * (alloc_h_ / 2);
      const size_t tight_need =
          static_cast<size_t>(stride) * h +
          static_cast<size_t>(stride) * ((h + 1) / 2);
      if (cur_len >= padded_need) {
        plane_h = alloc_h_;
      } else if (cur_len >= tight_need) {
        plane_h = h;
      } else {
        const size_t min_need =
            static_cast<size_t>(w) * h + static_cast<size_t>(w) * ch;
        if (cur_len < min_need) {
          buf->Unlock();
          buf->Release();
          return false;
        }
        stride = w;
        plane_h = h;
      }
      base_ptr = raw_data;
    }

    out_frame->width = w;
    out_frame->height = h;
    out_frame->y.resize(static_cast<size_t>(w) * h);
    out_frame->u.resize(static_cast<size_t>(cw) * ch);
    out_frame->v.resize(static_cast<size_t>(cw) * ch);

    for (uint32_t row = 0; row < h; ++row) {
      std::memcpy(out_frame->y.data() + static_cast<size_t>(row) * w,
                  base_ptr + static_cast<size_t>(row) * stride, w);
    }

    if (output_is_i420_) {
      const uint32_t u_stride = stride / 2;
      const uint8_t* u_src = base_ptr + static_cast<size_t>(stride) * plane_h;
      const uint8_t* v_src =
          u_src + static_cast<size_t>(u_stride) * (plane_h / 2);
      for (uint32_t row = 0; row < ch; ++row) {
        std::memcpy(out_frame->u.data() + static_cast<size_t>(row) * cw,
                    u_src + static_cast<size_t>(row) * u_stride, cw);
        std::memcpy(out_frame->v.data() + static_cast<size_t>(row) * cw,
                    v_src + static_cast<size_t>(row) * u_stride, cw);
      }
    } else {
      const uint8_t* uv_src = base_ptr + static_cast<size_t>(stride) * plane_h;
      for (uint32_t row = 0; row < ch; ++row) {
        const uint8_t* src_row = uv_src + static_cast<size_t>(row) * stride;
        uint8_t* u_dst = out_frame->u.data() + static_cast<size_t>(row) * cw;
        uint8_t* v_dst = out_frame->v.data() + static_cast<size_t>(row) * cw;
        for (uint32_t x = 0; x < cw; ++x) {
          u_dst[x] = src_row[x * 2];
          v_dst[x] = src_row[x * 2 + 1];
        }
      }
    }

    if (locked_2d) {
      buf2d->Unlock2D();
      buf2d->Release();
    } else {
      buf->Unlock();
    }
    buf->Release();
    return true;
  }

  bool com_init_ = false;
  bool mf_started_ = false;
  bool output_configured_ = false;
  bool output_is_i420_ = false;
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
