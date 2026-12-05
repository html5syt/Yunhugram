#include "clipboard_image.h"

#include <shellapi.h>
#include <wincodec.h>
#include <wrl/client.h>

#include <algorithm>
#include <cstdint>
#include <fstream>
#include <vector>

#include "utils.h"

namespace {

using Microsoft::WRL::ComPtr;

std::wstring MakeTempPngPath() {
  wchar_t dir[MAX_PATH] = {};
  if (GetTempPathW(MAX_PATH, dir) == 0) return L"";
  return std::wstring(dir) + L"yunhugram_clip_" +
         std::to_wstring(GetTickCount64()) + L".png";
}

bool IsSupportedImageExt(const std::wstring& path) {
  auto dot = path.find_last_of(L'.');
  if (dot == std::wstring::npos) return false;
  std::wstring ext = path.substr(dot + 1);
  std::transform(ext.begin(), ext.end(), ext.begin(), ::towlower);
  return ext == L"png" || ext == L"jpg" || ext == L"jpeg" || ext == L"webp";
}

bool EncodeBgraToPng(const uint8_t* bgra, UINT width, UINT height, UINT stride,
                     const std::wstring& out_path) {
  ComPtr<IWICImagingFactory> factory;
  if (FAILED(CoCreateInstance(CLSID_WICImagingFactory, nullptr,
                              CLSCTX_INPROC_SERVER, IID_PPV_ARGS(&factory)))) {
    return false;
  }
  ComPtr<IWICStream> stream;
  if (FAILED(factory->CreateStream(&stream))) return false;
  if (FAILED(stream->InitializeFromFilename(out_path.c_str(), GENERIC_WRITE))) {
    return false;
  }
  ComPtr<IWICBitmapEncoder> encoder;
  if (FAILED(factory->CreateEncoder(GUID_ContainerFormatPng, nullptr,
                                    &encoder))) {
    return false;
  }
  if (FAILED(encoder->Initialize(stream.Get(), WICBitmapEncoderNoCache))) {
    return false;
  }
  ComPtr<IWICBitmapFrameEncode> frame;
  if (FAILED(encoder->CreateNewFrame(&frame, nullptr))) return false;
  if (FAILED(frame->Initialize(nullptr))) return false;
  if (FAILED(frame->SetSize(width, height))) return false;
  WICPixelFormatGUID format = GUID_WICPixelFormat32bppBGRA;
  if (FAILED(frame->SetPixelFormat(&format))) return false;
  if (FAILED(frame->WritePixels(height, stride, stride * height,
                                const_cast<BYTE*>(bgra)))) {
    return false;
  }
  if (FAILED(frame->Commit())) return false;
  return SUCCEEDED(encoder->Commit());
}

}  // namespace

std::optional<std::string> ReadClipboardImageToTempFile(HWND owner) {
  if (!OpenClipboard(owner)) return std::nullopt;
  struct Guard {
    ~Guard() { CloseClipboard(); }
  } guard;

  // 1. Copied image file from Explorer (CF_HDROP)
  if (IsClipboardFormatAvailable(CF_HDROP)) {
    HANDLE hdrop = GetClipboardData(CF_HDROP);
    if (hdrop) {
      UINT count = DragQueryFileW(static_cast<HDROP>(hdrop), 0xFFFFFFFF,
                                  nullptr, 0);
      if (count > 0) {
        UINT len =
            DragQueryFileW(static_cast<HDROP>(hdrop), 0, nullptr, 0);
        if (len > 0) {
          std::wstring path(len + 1, L'\0');
          DragQueryFileW(static_cast<HDROP>(hdrop), 0, path.data(), len + 1);
          path.resize(len);
          if (IsSupportedImageExt(path)) {
            return Utf8FromUtf16(path.c_str());
          }
        }
      }
    }
  }

  // 2. Native PNG clipboard format
  UINT png_fmt = RegisterClipboardFormatW(L"PNG");
  if (png_fmt && IsClipboardFormatAvailable(png_fmt)) {
    HANDLE hdata = GetClipboardData(png_fmt);
    if (hdata) {
      const size_t size = GlobalSize(hdata);
      const void* ptr = GlobalLock(hdata);
      if (ptr && size > 8) {
        std::wstring out = MakeTempPngPath();
        std::ofstream ofs(out, std::ios::binary);
        if (ofs) {
          ofs.write(static_cast<const char*>(ptr),
                    static_cast<std::streamsize>(size));
          ofs.close();
          GlobalUnlock(hdata);
          return Utf8FromUtf16(out.c_str());
        }
      }
      if (ptr) GlobalUnlock(hdata);
    }
  }

  // 3. Standard DIB bitmap (screenshots / Paint / browsers)
  if (IsClipboardFormatAvailable(CF_DIB)) {
    HANDLE hdata = GetClipboardData(CF_DIB);
    if (hdata) {
      const size_t total = GlobalSize(hdata);
      const uint8_t* raw = static_cast<const uint8_t*>(GlobalLock(hdata));
      if (raw && total >= sizeof(BITMAPINFOHEADER)) {
        const auto* hdr = reinterpret_cast<const BITMAPINFOHEADER*>(raw);
        const int32_t w = hdr->biWidth;
        const int32_t h_signed = hdr->biHeight;
        const uint32_t h = static_cast<uint32_t>(h_signed < 0 ? -h_signed : h_signed);
        const bool top_down = h_signed < 0;
        const uint16_t bpp = hdr->biBitCount;
        if (w > 0 && h > 0 && w <= 8192 && h <= 8192 &&
            (bpp == 24 || bpp == 32) &&
            (hdr->biCompression == BI_RGB || hdr->biCompression == BI_BITFIELDS)) {
          size_t offset = hdr->biSize;
          if (hdr->biCompression == BI_BITFIELDS && hdr->biSize == sizeof(BITMAPINFOHEADER)) {
            offset += 12;
          }
          const size_t src_stride = ((static_cast<size_t>(w) * bpp + 31) / 32) * 4;
          if (offset + src_stride * h <= total) {
            const uint8_t* pixels = raw + offset;
            const size_t dst_stride = static_cast<size_t>(w) * 4;
            std::vector<uint8_t> bgra(dst_stride * h);
            for (uint32_t y = 0; y < h; ++y) {
              const uint32_t src_y = top_down ? y : (h - 1 - y);
              const uint8_t* srow = pixels + src_y * src_stride;
              uint8_t* drow = bgra.data() + y * dst_stride;
              if (bpp == 32) {
                bool any_alpha = false;
                for (int32_t x = 0; x < w; ++x) {
                  drow[x * 4 + 0] = srow[x * 4 + 0];
                  drow[x * 4 + 1] = srow[x * 4 + 1];
                  drow[x * 4 + 2] = srow[x * 4 + 2];
                  const uint8_t a = srow[x * 4 + 3];
                  drow[x * 4 + 3] = a;
                  if (a != 0) any_alpha = true;
                }
                if (!any_alpha) {
                  for (int32_t x = 0; x < w; ++x) drow[x * 4 + 3] = 255;
                }
              } else {
                for (int32_t x = 0; x < w; ++x) {
                  drow[x * 4 + 0] = srow[x * 3 + 0];
                  drow[x * 4 + 1] = srow[x * 3 + 1];
                  drow[x * 4 + 2] = srow[x * 3 + 2];
                  drow[x * 4 + 3] = 255;
                }
              }
            }
            GlobalUnlock(hdata);
            std::wstring out = MakeTempPngPath();
            if (!out.empty() &&
                EncodeBgraToPng(bgra.data(), static_cast<UINT>(w), h,
                                static_cast<UINT>(dst_stride), out)) {
              return Utf8FromUtf16(out.c_str());
            }
            return std::nullopt;
          }
        }
      }
      if (raw) GlobalUnlock(hdata);
    }
  }
  return std::nullopt;
}
