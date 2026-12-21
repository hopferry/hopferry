// Must come before windows.h, which would pull in an older version.
#include <winsock2.h>

#include "flutter_window.h"

#include <flutter/standard_method_codec.h>
#include <ws2ipdef.h>
#include <iphlpapi.h>
#include <netlistmgr.h>
#include <shellapi.h>
#include <wrl/client.h>

#include <optional>
#include <string>

#include "flutter/generated_plugin_registrant.h"
#include "resource.h"

namespace {

constexpr UINT kIconMessage = WM_APP + 1;
constexpr UINT kExitMessage = WM_APP + 2;
constexpr UINT_PTR kExitTimer = 4275;
constexpr UINT_PTR kNetworkTimer = 4276;
constexpr UINT kMenuOpen = 1;
constexpr UINT kMenuQuit = 2;
constexpr wchar_t kName[] = L"HopFerry";
constexpr wchar_t kRunKey[] =
    L"Software\\Microsoft\\Windows\\CurrentVersion\\Run";
constexpr wchar_t kApprovedKey[] =
    L"Software\\Microsoft\\Windows\\CurrentVersion\\Explorer\\"
    L"StartupApproved\\Run";

// Explorer announces a new taskbar with this, such as after a crash.
UINT TaskbarCreated() {
  static const UINT message = ::RegisterWindowMessageW(L"TaskbarCreated");
  return message;
}

bool Flag(const flutter::EncodableValue* arguments, const char* name) {
  const auto* map = std::get_if<flutter::EncodableMap>(arguments);
  if (map == nullptr) {
    return false;
  }
  const auto found = map->find(flutter::EncodableValue(name));
  if (found == map->end()) {
    return false;
  }
  const auto* value = std::get_if<bool>(&found->second);
  return value != nullptr && *value;
}

std::wstring Wide(const std::string& text) {
  if (text.empty()) {
    return std::wstring();
  }
  const int size = ::MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS,
                                         text.data(),
                                         static_cast<int>(text.size()),
                                         nullptr, 0);
  if (size <= 0) {
    return std::wstring();
  }
  std::wstring wide(size, L'\0');
  ::MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, text.data(),
                        static_cast<int>(text.size()), wide.data(), size);
  return wide;
}

std::string Text(const flutter::EncodableValue* arguments, const char* name) {
  const auto* map = std::get_if<flutter::EncodableMap>(arguments);
  if (map == nullptr) {
    return std::string();
  }
  const auto found = map->find(flutter::EncodableValue(name));
  if (found == map->end()) {
    return std::string();
  }
  const auto* value = std::get_if<std::string>(&found->second);
  return value == nullptr ? std::string() : *value;
}

std::wstring Folder(const std::wstring& path) {
  const size_t slash = path.find_last_of(L"\\/");
  return slash == std::wstring::npos ? std::wstring() : path.substr(0, slash);
}

std::wstring ThisExe() {
  std::wstring path(32768, L'\0');
  const DWORD length = ::GetModuleFileNameW(nullptr, path.data(),
                                            static_cast<DWORD>(path.size()));
  if (length == 0 || length >= path.size()) {
    return std::wstring();
  }
  path.resize(length);
  return path;
}

bool Launch(const std::wstring& exe, const std::wstring& arguments) {
  std::wstring command = L"\"" + exe + L"\" " + arguments;
  STARTUPINFOW startup{sizeof(startup)};
  PROCESS_INFORMATION process{};
  if (!::CreateProcessW(exe.c_str(), command.data(), nullptr, nullptr, FALSE,
                        0, nullptr, Folder(exe).c_str(), &startup,
                        &process)) {
    return false;
  }
  ::CloseHandle(process.hThread);
  ::CloseHandle(process.hProcess);
  return true;
}

// The download was checked by the core. An installed copy asks Velopack's
// Update.exe beside its folder to swap it in once HopFerry has closed, then to
// reopen it. A copy from the ZIP runs the installer, which opens the new one.
bool Install(const std::string& path, const std::string& kind) {
  const std::wstring file = Wide(path);
  if (file.empty() || ::GetFileAttributesW(file.c_str()) ==
                          INVALID_FILE_ATTRIBUTES) {
    return false;
  }
  if (kind == "windows-setup") {
    return Launch(file, L"");
  }
  if (kind != "windows") {
    return false;
  }
  const std::wstring update = Folder(Folder(ThisExe())) + L"\\Update.exe";
  return Launch(update, L"apply --package \"" + file + L"\" --waitPid " +
                            std::to_wstring(::GetCurrentProcessId()));
}

// Writing the entry on every launch also corrects the path of a moved folder.
bool SetAutostart(bool enabled) {
  if (!enabled) {
    ::RegDeleteKeyValueW(HKEY_CURRENT_USER, kRunKey, kName);
    return true;
  }
  const std::wstring path = ThisExe();
  if (path.empty()) {
    return false;
  }
  const std::wstring command = L"\"" + path + L"\" --background";
  if (::RegSetKeyValueW(
          HKEY_CURRENT_USER, kRunKey, kName, REG_SZ, command.c_str(),
          static_cast<DWORD>((command.size() + 1) * sizeof(wchar_t))) !=
      ERROR_SUCCESS) {
    return false;
  }
  // Task Manager records its own switch here. An odd first byte means off.
  BYTE approved[32] = {};
  DWORD size = sizeof(approved);
  const LSTATUS status =
      ::RegGetValueW(HKEY_CURRENT_USER, kApprovedKey, kName, RRF_RT_REG_BINARY,
                     nullptr, approved, &size);
  return status != ERROR_SUCCESS || (approved[0] & 1) == 0;
}

// True for working internet that Windows doesn't class as metered, reached
// through Wi-Fi or a cable and not a mobile broadband adapter.
bool HomeInternet() {
  Microsoft::WRL::ComPtr<INetworkListManager> manager;
  if (FAILED(::CoCreateInstance(__uuidof(NetworkListManager), nullptr,
                                CLSCTX_ALL, IID_PPV_ARGS(&manager)))) {
    return false;
  }
  VARIANT_BOOL internet = VARIANT_FALSE;
  if (FAILED(manager->get_IsConnectedToInternet(&internet)) ||
      internet == VARIANT_FALSE) {
    return false;
  }
  Microsoft::WRL::ComPtr<INetworkCostManager> costs;
  DWORD cost = NLM_CONNECTION_COST_UNKNOWN;
  if (FAILED(manager.As(&costs)) || FAILED(costs->GetCost(&cost, nullptr))) {
    cost = NLM_CONNECTION_COST_UNKNOWN;
  }
  sockaddr_in somewhere{};
  somewhere.sin_family = AF_INET;
  somewhere.sin_addr.s_addr = 0x08080808;  // Only looked up, never contacted.
  DWORD index = 0;
  if (::GetBestInterfaceEx(reinterpret_cast<sockaddr*>(&somewhere), &index) !=
      NO_ERROR) {
    return false;
  }
  MIB_IF_ROW2 row{};
  row.InterfaceIndex = index;
  if (::GetIfEntry2(&row) != NO_ERROR) {
    return false;
  }
  // Some PCs run without the service that knows about metered connections.
  // Trust only a cable there, because Wi-Fi could be a phone.
  if (cost == NLM_CONNECTION_COST_UNKNOWN) {
    return row.Type == IF_TYPE_ETHERNET_CSMACD;
  }
  return (cost & NLM_CONNECTION_COST_UNRESTRICTED) != 0 &&
         row.Type != IF_TYPE_WWANPP && row.Type != IF_TYPE_WWANPP2;
}

}  // namespace

FlutterWindow::FlutterWindow(const flutter::DartProject& project, bool hidden)
    : hidden_(hidden), project_(project) {}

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
  channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      flutter_controller_->engine()->messenger(), "hopferry/device",
      &flutter::StandardMethodCodec::GetInstance());
  channel_->SetMethodCallHandler([this](const auto& call, auto result) {
    HandleCall(call, std::move(result));
  });
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    if (!hidden_) {
      this->Show();
    }
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OnDestroy() {
  channel_ = nullptr;
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  // Handled before Flutter, which would treat closing the window as an exit.
  if (message == WM_CLOSE && background_) {
    hidden_ = true;
    AddIcon();
    ::ShowWindow(hwnd, SW_HIDE);
    if (channel_) {
      channel_->InvokeMethod("hidden", nullptr);
    }
    return 0;
  }
  if (message == OpenMessage()) {
    Reveal();
    return 0;
  }
  if (message == TaskbarCreated()) {
    icon_ = false;
    if (background_) {
      AddIcon();
    }
    return 0;
  }
  switch (message) {
    case kIconMessage:
      switch (LOWORD(lparam)) {
        case WM_LBUTTONUP:
        case NIN_BALLOONUSERCLICK:
          Reveal();
          break;
        case WM_RBUTTONUP:
          ShowMenu();
          break;
      }
      return 0;
    case WM_TIMER:
      if (wparam == kNetworkTimer) {
        ReportNetwork();
        return 0;
      }
      if (wparam != kExitTimer) {
        break;
      }
      [[fallthrough]];
    case kExitMessage:
      ::KillTimer(hwnd, kExitTimer);
      ::DestroyWindow(hwnd);
      return 0;
    case WM_DESTROY:
      RemoveIcon();
      break;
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

UINT FlutterWindow::OpenMessage() {
  static const UINT message = ::RegisterWindowMessageW(L"HopFerry.Open");
  return message;
}

void FlutterWindow::HandleCall(
    const flutter::MethodCall<flutter::EncodableValue>& call,
    std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
  const std::string& method = call.method_name();
  bool done = true;
  if (method == "mode") {
    done = SetMode(Flag(call.arguments(), "background"),
                   Flag(call.arguments(), "autostart"));
  } else if (method == "watch") {
    if (Flag(call.arguments(), "on")) {
      ::SetTimer(GetHandle(), kNetworkTimer, 5000, nullptr);
      ReportNetwork();
    } else {
      ::KillTimer(GetHandle(), kNetworkTimer);
    }
  } else if (method == "explain") {
    Balloon(L"HopFerry is still helping",
            L"It carries messages from here. Right-click the icon to quit.");
  } else if (method == "notify") {
    if (::GetForegroundWindow() != GetHandle()) {
      if (icon_) {
        Balloon(kName, L"New message from a friend");
      } else {
        FLASHWINFO flash{sizeof(flash), GetHandle(),
                         FLASHW_TRAY | FLASHW_TIMERNOFG, 0, 0};
        ::FlashWindowEx(&flash);
      }
    }
  } else if (method == "open") {
    done = reinterpret_cast<INT_PTR>(::ShellExecuteW(
               nullptr, L"open",
               L"https://hopferry.github.io/hopferry/#download", nullptr,
               nullptr, SW_SHOWNORMAL)) > 32;
  } else if (method == "install") {
    const bool started = Install(Text(call.arguments(), "path"),
                                 Text(call.arguments(), "kind"));
    result->Success(flutter::EncodableValue(
        std::string(started ? "started" : "failed")));
    // Saves and closes, so the new version can take its place.
    if (started) {
      Quit();
    }
    return;
  } else if (method == "exit") {
    ::PostMessageW(GetHandle(), kExitMessage, 0, 0);
  } else {
    result->NotImplemented();
    return;
  }
  result->Success(flutter::EncodableValue(done));
}

bool FlutterWindow::SetMode(bool background, bool autostart) {
  background_ = background;
  if (background) {
    AddIcon();
  } else {
    RemoveIcon();
    // Never leave a hidden window without a way back to it.
    if (hidden_) {
      Reveal();
    }
  }
  return SetAutostart(background && autostart);
}

void FlutterWindow::ReportNetwork() {
  if (channel_) {
    channel_->InvokeMethod(
        "network", std::make_unique<flutter::EncodableValue>(HomeInternet()));
  }
}

void FlutterWindow::Reveal() {
  hidden_ = false;
  HWND window = GetHandle();
  ::ShowWindow(window, ::IsIconic(window) ? SW_RESTORE : SW_SHOW);
  ::SetForegroundWindow(window);
  if (flutter_controller_) {
    flutter_controller_->ForceRedraw();
  }
}

// Dart saves first and answers with "exit". The timer covers no answer.
void FlutterWindow::Quit() {
  ::SetTimer(GetHandle(), kExitTimer, 1500, nullptr);
  if (channel_) {
    channel_->InvokeMethod("quit", nullptr);
  }
}

void FlutterWindow::ShowMenu() {
  HWND window = GetHandle();
  HMENU menu = ::CreatePopupMenu();
  if (menu == nullptr) {
    return;
  }
  ::AppendMenuW(menu, MF_STRING, kMenuOpen, L"Open HopFerry");
  ::AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
  ::AppendMenuW(menu, MF_STRING, kMenuQuit, L"Quit");
  ::SetMenuDefaultItem(menu, kMenuOpen, FALSE);
  POINT at{};
  ::GetCursorPos(&at);
  // Without these two steps the menu stays open after clicking elsewhere.
  ::SetForegroundWindow(window);
  const int choice =
      ::TrackPopupMenu(menu, TPM_RETURNCMD | TPM_NONOTIFY | TPM_RIGHTBUTTON,
                       at.x, at.y, 0, window, nullptr);
  ::PostMessageW(window, WM_NULL, 0, 0);
  ::DestroyMenu(menu);
  if (choice == static_cast<int>(kMenuOpen)) {
    Reveal();
  } else if (choice == static_cast<int>(kMenuQuit)) {
    Quit();
  }
}

void FlutterWindow::AddIcon() {
  if (icon_) {
    return;
  }
  NOTIFYICONDATAW data{};
  data.cbSize = sizeof(data);
  data.hWnd = GetHandle();
  data.uID = 1;
  data.uFlags = NIF_ICON | NIF_MESSAGE | NIF_TIP;
  data.uCallbackMessage = kIconMessage;
  data.hIcon =
      ::LoadIconW(::GetModuleHandleW(nullptr), MAKEINTRESOURCEW(IDI_APP_ICON));
  ::wcscpy_s(data.szTip, L"HopFerry is helping nearby");
  icon_ = ::Shell_NotifyIconW(NIM_ADD, &data) != FALSE;
}

void FlutterWindow::RemoveIcon() {
  if (!icon_) {
    return;
  }
  NOTIFYICONDATAW data{};
  data.cbSize = sizeof(data);
  data.hWnd = GetHandle();
  data.uID = 1;
  ::Shell_NotifyIconW(NIM_DELETE, &data);
  icon_ = false;
}

void FlutterWindow::Balloon(const wchar_t* title, const wchar_t* text) {
  if (!icon_) {
    return;
  }
  NOTIFYICONDATAW data{};
  data.cbSize = sizeof(data);
  data.hWnd = GetHandle();
  data.uID = 1;
  data.uFlags = NIF_INFO;
  data.dwInfoFlags = NIIF_USER;
  data.hBalloonIcon =
      ::LoadIconW(::GetModuleHandleW(nullptr), MAKEINTRESOURCEW(IDI_APP_ICON));
  ::wcscpy_s(data.szInfoTitle, title);
  ::wcscpy_s(data.szInfo, text);
  ::Shell_NotifyIconW(NIM_MODIFY, &data);
}
