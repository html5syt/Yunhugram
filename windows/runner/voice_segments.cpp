#include <windows.h>
#include <mfapi.h>
#include <mfidl.h>
#include <mferror.h>
#include <mfreadwrite.h>
#include <wrl/client.h>

#include <cmath>
#include <limits>

namespace {
using Microsoft::WRL::ComPtr;

// 每次处理在独立 Dart 隔离区中执行，按调用配对 COM 与媒体平台的生命周期。
class MediaSession {
 public:
  MediaSession() : com_(CoInitializeEx(nullptr, COINIT_MULTITHREADED)) {
    status = FAILED(com_) ? com_ : MFStartup(MF_VERSION);
  }
  ~MediaSession() {
    if (SUCCEEDED(status)) MFShutdown();
    if (SUCCEEDED(com_)) CoUninitialize();
  }
  HRESULT status;

 private:
  HRESULT com_;
};

HRESULT ReadAac(const wchar_t* path, IMFSourceReader** reader,
                IMFMediaType** type) {
  ComPtr<IMFSourceReader> source;
  HRESULT hr = MFCreateSourceReaderFromURL(path, nullptr, &source);
  if (FAILED(hr)) return hr;
  constexpr DWORD audio = static_cast<DWORD>(MF_SOURCE_READER_FIRST_AUDIO_STREAM);
  hr = source->SetStreamSelection(static_cast<DWORD>(MF_SOURCE_READER_ALL_STREAMS), FALSE);
  if (FAILED(hr)) return hr;
  hr = source->SetStreamSelection(audio, TRUE);
  if (FAILED(hr)) return hr;
  ComPtr<IMFMediaType> format;
  hr = source->GetNativeMediaType(audio, 0, &format);
  if (FAILED(hr)) return hr;
  GUID subtype{};
  hr = format->GetGUID(MF_MT_SUBTYPE, &subtype);
  if (FAILED(hr)) return hr;
  if (subtype != MFAudioFormat_AAC) return MF_E_INVALIDMEDIATYPE;
  hr = source->SetCurrentMediaType(audio, nullptr, format.Get());
  if (FAILED(hr)) return hr;
  *reader = source.Detach();
  *type = format.Detach();
  return S_OK;
}

HRESULT CopyAac(IMFSourceReader* source, IMFSinkWriter* writer, DWORD stream,
                UINT32 rate, double left, double right, LONGLONG* end) {
  constexpr DWORD audio = static_cast<DWORD>(MF_SOURCE_READER_FIRST_AUDIO_STREAM);
  LONGLONG total = 0;
  if (left > 0 || right < 1) {
    PROPVARIANT value{};
    const HRESULT hr = source->GetPresentationAttribute(
        static_cast<DWORD>(MF_SOURCE_READER_MEDIASOURCE), MF_PD_DURATION, &value);
    if (SUCCEEDED(hr) && value.vt == VT_UI8) {
      total = static_cast<LONGLONG>(value.uhVal.QuadPart);
    }
    PropVariantClear(&value);
    if (FAILED(hr)) return hr;
    if (total <= 0) return MF_E_INVALIDMEDIATYPE;
  }
  const auto from = static_cast<LONGLONG>(left * static_cast<double>(total));
  const auto until = right == 1 ? std::numeric_limits<LONGLONG>::max()
      : static_cast<LONGLONG>(right * static_cast<double>(total));
  const auto base = *end;
  LONGLONG origin = 0, first = 0;
  bool have_origin = false, wrote = false;
  for (;;) {
    DWORD flags = 0;
    LONGLONG time = 0;
    ComPtr<IMFSample> sample;
    HRESULT hr = source->ReadSample(audio, 0, nullptr, &flags, &time, &sample);
    if (FAILED(hr)) return hr;
    if (flags & (MF_SOURCE_READERF_ERROR | MF_SOURCE_READERF_CURRENTMEDIATYPECHANGED)) {
      return MF_E_INVALIDMEDIATYPE;
    }
    if (sample) {
      if (!have_origin) {
        origin = time;
        have_origin = true;
      }
      const auto offset = time - origin;
      if (offset < 0) return MF_E_INVALIDMEDIATYPE;
      if (offset >= until) break;
      if (offset >= from) {
        if (!wrote) first = offset;
        const auto timestamp = base + offset - first;
        LONGLONG duration = 0;
        if (FAILED(sample->GetSampleDuration(&duration)) || duration <= 0) {
          duration = (10240000000LL + rate - 1) / rate;
        }
        hr = sample->SetSampleTime(timestamp);
        if (FAILED(hr)) return hr;
        hr = sample->SetSampleDuration(duration);
        if (FAILED(hr)) return hr;
        hr = writer->WriteSample(stream, sample.Get());
        if (FAILED(hr)) return hr;
        *end = timestamp + duration;
        wrote = true;
      }
    }
    if (flags & MF_SOURCE_READERF_ENDOFSTREAM) break;
  }
  return wrote ? S_OK : MF_E_INVALIDMEDIATYPE;
}

HRESULT Remux(const wchar_t* previous, const wchar_t* segment,
              const wchar_t* output, double left, double right) {
  ComPtr<IMFSourceReader> first, next;
  ComPtr<IMFMediaType> format, next_format;
  HRESULT hr = ReadAac(previous, &first, &format);
  if (FAILED(hr)) return hr;
  UINT32 rate = 0;
  hr = format->GetUINT32(MF_MT_AUDIO_SAMPLES_PER_SECOND, &rate);
  if (FAILED(hr) || rate == 0) return MF_E_INVALIDMEDIATYPE;
  if (segment) {
    hr = ReadAac(segment, &next, &next_format);
    if (FAILED(hr)) return hr;
    DWORD flags = 0;
    hr = format->IsEqual(next_format.Get(), &flags);
    constexpr DWORD required = MF_MEDIATYPE_EQUAL_FORMAT_TYPES |
                               MF_MEDIATYPE_EQUAL_FORMAT_USER_DATA;
    if (FAILED(hr) || (flags & required) != required ||
        MFGetAttributeUINT32(next_format.Get(), MF_MT_AUDIO_SAMPLES_PER_SECOND, 0) != rate ||
        MFGetAttributeUINT32(next_format.Get(), MF_MT_AUDIO_NUM_CHANNELS, 0) !=
            MFGetAttributeUINT32(format.Get(), MF_MT_AUDIO_NUM_CHANNELS, 0)) {
      return MF_E_INVALIDMEDIATYPE;
    }
  }
  ComPtr<IMFAttributes> attributes;
  hr = MFCreateAttributes(&attributes, 1);
  if (FAILED(hr)) return hr;
  hr = attributes->SetUINT32(MF_READWRITE_DISABLE_CONVERTERS, TRUE);
  if (FAILED(hr)) return hr;
  ComPtr<IMFSinkWriter> writer;
  hr = MFCreateSinkWriterFromURL(output, nullptr, attributes.Get(), &writer);
  if (FAILED(hr)) return hr;
  DWORD stream = 0;
  hr = writer->AddStream(format.Get(), &stream);
  if (FAILED(hr)) return hr;
  hr = writer->SetInputMediaType(stream, format.Get(), nullptr);
  if (FAILED(hr)) return hr;
  hr = writer->BeginWriting();
  if (FAILED(hr)) return hr;
  LONGLONG end = 0;
  hr = CopyAac(first.Get(), writer.Get(), stream, rate, left, right, &end);
  if (FAILED(hr)) return hr;
  if (next) {
    hr = CopyAac(next.Get(), writer.Get(), stream, rate, 0, 1, &end);
    if (FAILED(hr)) return hr;
  }
  return writer->Finalize();
}
}  // namespace

// 直接复制压缩帧，不把桌面语音转成其他编码。
extern "C" __declspec(dllexport) HRESULT yunhugram_copy_voice(
    const wchar_t* previous, const wchar_t* segment, const wchar_t* output,
    double left, double right) {
  if (!previous || !output || !std::isfinite(left) || !std::isfinite(right) ||
      left < 0 || right > 1 || left >= right) {
    return E_INVALIDARG;
  }
  const MediaSession media;
  if (FAILED(media.status)) return media.status;
  const HRESULT hr = Remux(previous, segment, output, left, right);
  if (FAILED(hr)) DeleteFileW(output);
  return hr;
}
