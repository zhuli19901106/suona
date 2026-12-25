#include "flutter_window.h"

#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>
#include <shellapi.h>
#include <shlobj.h>
#include <wincodec.h>
#include <wrl/client.h>

#include <cstring>
#include <optional>
#include <string>
#include <vector>

#include "flutter/generated_plugin_registrant.h"

namespace {

std::wstring Utf8ToWide(const std::string& value) {
  if (value.empty()) return std::wstring();
  int length = MultiByteToWideChar(CP_UTF8, 0, value.data(),
                                   static_cast<int>(value.size()), nullptr, 0);
  if (length <= 0) return std::wstring();
  std::wstring out(static_cast<size_t>(length), L'\0');
  MultiByteToWideChar(CP_UTF8, 0, value.data(),
                      static_cast<int>(value.size()), out.data(), length);
  return out;
}

bool RecycleFile(const std::wstring& path) {
  if (path.empty()) return false;
  std::vector<wchar_t> from(path.begin(), path.end());
  from.push_back(L'\0');
  from.push_back(L'\0');
  SHFILEOPSTRUCTW op{};
  op.wFunc = FO_DELETE;
  op.pFrom = from.data();
  op.fFlags = FOF_ALLOWUNDO | FOF_NOCONFIRMATION | FOF_SILENT |
              FOF_NOERRORUI;
  return SHFileOperationW(&op) == 0 && !op.fAnyOperationsAborted;
}

HGLOBAL CreateFileDrop(const std::wstring& path) {
  const size_t chars = path.size() + 2;
  const size_t bytes = sizeof(DROPFILES) + chars * sizeof(wchar_t);
  HGLOBAL mem = GlobalAlloc(GMEM_MOVEABLE | GMEM_ZEROINIT, bytes);
  if (!mem) return nullptr;
  auto* drop = static_cast<DROPFILES*>(GlobalLock(mem));
  if (!drop) {
    GlobalFree(mem);
    return nullptr;
  }
  drop->pFiles = sizeof(DROPFILES);
  drop->fWide = TRUE;
  auto* dest = reinterpret_cast<wchar_t*>(
      reinterpret_cast<BYTE*>(drop) + sizeof(DROPFILES));
  std::memcpy(dest, path.c_str(), path.size() * sizeof(wchar_t));
  GlobalUnlock(mem);
  return mem;
}

HGLOBAL CreateDibFromImage(const std::wstring& path) {
  using Microsoft::WRL::ComPtr;
  ComPtr<IWICImagingFactory> factory;
  HRESULT hr = CoCreateInstance(CLSID_WICImagingFactory, nullptr,
                                CLSCTX_INPROC_SERVER,
                                IID_PPV_ARGS(&factory));
  if (FAILED(hr) || !factory) return nullptr;

  ComPtr<IWICBitmapDecoder> decoder;
  hr = factory->CreateDecoderFromFilename(
      path.c_str(), nullptr, GENERIC_READ, WICDecodeMetadataCacheOnLoad,
      &decoder);
  if (FAILED(hr) || !decoder) return nullptr;

  ComPtr<IWICBitmapFrameDecode> frame;
  hr = decoder->GetFrame(0, &frame);
  if (FAILED(hr) || !frame) return nullptr;

  UINT width = 0;
  UINT height = 0;
  frame->GetSize(&width, &height);
  if (width == 0 || height == 0) return nullptr;

  ComPtr<IWICBitmapSource> source = frame;
  const UINT max_dim = 4096;
  if (width > max_dim || height > max_dim) {
    double scale = static_cast<double>(max_dim) /
                   static_cast<double>(width > height ? width : height);
    UINT nw = static_cast<UINT>(width * scale);
    UINT nh = static_cast<UINT>(height * scale);
    if (nw < 1) nw = 1;
    if (nh < 1) nh = 1;
    ComPtr<IWICBitmapScaler> scaler;
    if (SUCCEEDED(factory->CreateBitmapScaler(&scaler)) && scaler &&
        SUCCEEDED(scaler->Initialize(frame.Get(), nw, nh,
                                     WICBitmapInterpolationModeHighQualityCubic))) {
      source = scaler;
      width = nw;
      height = nh;
    }
  }

  ComPtr<IWICFormatConverter> converter;
  hr = factory->CreateFormatConverter(&converter);
  if (FAILED(hr) || !converter) return nullptr;
  hr = converter->Initialize(
      source.Get(), GUID_WICPixelFormat32bppBGRA, WICBitmapDitherTypeNone,
      nullptr, 0.0, WICBitmapPaletteTypeCustom);
  if (FAILED(hr)) return nullptr;

  const UINT stride = width * 4;
  const size_t image_size = static_cast<size_t>(stride) * height;
  const size_t total = sizeof(BITMAPINFOHEADER) + image_size;
  HGLOBAL mem = GlobalAlloc(GMEM_MOVEABLE, total);
  if (!mem) return nullptr;
  auto* base = static_cast<BYTE*>(GlobalLock(mem));
  if (!base) {
    GlobalFree(mem);
    return nullptr;
  }
  BITMAPINFOHEADER bih{};
  bih.biSize = sizeof(BITMAPINFOHEADER);
  bih.biWidth = static_cast<LONG>(width);
  bih.biHeight = -static_cast<LONG>(height);
  bih.biPlanes = 1;
  bih.biBitCount = 32;
  bih.biCompression = BI_RGB;
  bih.biSizeImage = static_cast<DWORD>(image_size);
  std::memcpy(base, &bih, sizeof(bih));
  hr = converter->CopyPixels(nullptr, stride, static_cast<UINT>(image_size),
                             base + sizeof(BITMAPINFOHEADER));
  GlobalUnlock(mem);
  if (FAILED(hr)) {
    GlobalFree(mem);
    return nullptr;
  }
  return mem;
}

bool CopyImageFile(const std::wstring& path) {
  if (path.empty()) return false;
  HGLOBAL drop = CreateFileDrop(path);
  HGLOBAL dib = CreateDibFromImage(path);
  if (!drop && !dib) return false;
  if (!OpenClipboard(nullptr)) {
    if (drop) GlobalFree(drop);
    if (dib) GlobalFree(dib);
    return false;
  }
  EmptyClipboard();
  bool ok = false;
  if (drop) {
    if (SetClipboardData(CF_HDROP, drop)) {
      ok = true;
    } else {
      GlobalFree(drop);
    }
  }
  if (dib) {
    if (SetClipboardData(CF_DIB, dib)) {
      ok = true;
    } else {
      GlobalFree(dib);
    }
  }
  CloseClipboard();
  return ok;
}

}  // namespace

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  RECT frame = GetClientArea();

  // The size here must match the window dimensions to avoid unnecessary surface
  // creation / destruction in the startup path.
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  // Ensure that basic setup of the controller was successful.
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());

  // Suona: send system close requests to Dart (hide-to-tray vs. real exit).
  window_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(), "suona/window",
          &flutter::StandardMethodCodec::GetInstance());
  window_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        if (call.method_name() == "allowClose") {
          allow_close_ = true;
          result->Success();
        } else if (call.method_name() == "recycleFile") {
          const auto* path = std::get_if<std::string>(call.arguments());
          if (!path) {
            result->Success(flutter::EncodableValue(false));
          } else {
            result->Success(
                flutter::EncodableValue(RecycleFile(Utf8ToWide(*path))));
          }
        } else if (call.method_name() == "copyImageFile") {
          const auto* path = std::get_if<std::string>(call.arguments());
          if (!path) {
            result->Success(flutter::EncodableValue(false));
          } else {
            result->Success(
                flutter::EncodableValue(CopyImageFile(Utf8ToWide(*path))));
          }
        } else {
          result->NotImplemented();
        }
      });

  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OnDestroy() {
  window_channel_.reset();
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  // Suona: intercept system close (Alt+F4 / taskbar / WM_CLOSE) and let Dart decide.
  if (message == WM_SYSKEYDOWN && wparam == VK_F4 &&
      (GetKeyState(VK_MENU) & 0x8000) != 0 && window_channel_ &&
      !allow_close_) {
    window_channel_->InvokeMethod("closeRequested", nullptr);
    return 0;
  }
  if (message == WM_SYSCOMMAND && (wparam & 0xFFF0) == SC_CLOSE &&
      window_channel_ && !allow_close_) {
    window_channel_->InvokeMethod("closeRequested", nullptr);
    return 0;
  }
  if (message == WM_CLOSE && window_channel_ && !allow_close_) {
    window_channel_->InvokeMethod("closeRequested", nullptr);
    return 0;
  }

  // Give Flutter, including plugins, an opportunity to handle window messages.
  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  switch (message) {
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
