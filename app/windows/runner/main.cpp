#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>

#include <algorithm>

#include "flutter_window.h"
#include "utils.h"

namespace {

// Velopack runs HopFerry with one of these while installing, updating or
// removing it, and expects it to finish within seconds. Removing it also
// removes the sign-in entry, if it belongs to this copy.
bool VelopackHook(const std::vector<std::string>& arguments) {
  if (arguments.empty() || arguments[0].rfind("--veloapp-", 0) != 0) {
    return false;
  }
  if (arguments[0] == "--veloapp-uninstall") {
    constexpr wchar_t kRunKey[] =
        L"Software\\Microsoft\\Windows\\CurrentVersion\\Run";
    wchar_t exe[32768] = {};
    wchar_t entry[32768] = {};
    DWORD size = sizeof(entry);
    const DWORD length = ::GetModuleFileNameW(nullptr, exe, 32768);
    if (length > 0 && length < 32768 &&
        ::RegGetValueW(HKEY_CURRENT_USER, kRunKey, L"HopFerry", RRF_RT_REG_SZ,
                       nullptr, entry, &size) == ERROR_SUCCESS &&
        ::CompareStringOrdinal(entry + 1, static_cast<int>(length), exe,
                               static_cast<int>(length), TRUE) == CSTR_EQUAL) {
      ::RegDeleteKeyValueW(HKEY_CURRENT_USER, kRunKey, L"HopFerry");
    }
  }
  return true;
}

// Two copies would overwrite each other's saved chats. Returns false after
// asking the running copy to come forward, unless this start is a quiet one.
bool ClaimSingleInstance(bool background) {
  // Held until the process exits.
  HANDLE mutex = ::CreateMutexW(nullptr, TRUE, L"Local\\HopFerry.Running");
  if (mutex == nullptr || ::GetLastError() != ERROR_ALREADY_EXISTS) {
    return true;
  }
  if (background) {
    return false;
  }
  // The other copy may still be opening or just about to finish closing.
  for (int i = 0; i < 50; ++i) {
    DWORD wait = ::WaitForSingleObject(mutex, 100);
    if (wait == WAIT_OBJECT_0 || wait == WAIT_ABANDONED) {
      return true;
    }
    HWND window = ::FindWindowW(L"FLUTTER_RUNNER_WIN32_WINDOW", L"HopFerry");
    if (window != nullptr) {
      DWORD process = 0;
      ::GetWindowThreadProcessId(window, &process);
      ::AllowSetForegroundWindow(process);
      ::PostMessageW(window, FlutterWindow::OpenMessage(), 0, 0);
      return false;
    }
  }
  return false;
}

}  // namespace

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();
  if (VelopackHook(command_line_arguments)) {
    return EXIT_SUCCESS;
  }
  const bool background =
      std::find(command_line_arguments.begin(), command_line_arguments.end(),
                "--background") != command_line_arguments.end();
  if (!ClaimSingleInstance(background)) {
    return EXIT_SUCCESS;
  }

  // Initialize COM, so that it is available for use in the library and/or
  // plugins.
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  flutter::DartProject project(L"data");

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project, background);
  Win32Window::Point origin(10, 10);
  Win32Window::Size size(1280, 720);
  if (!window.Create(L"HopFerry", origin, size)) {
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  ::CoUninitialize();
  return EXIT_SUCCESS;
}
