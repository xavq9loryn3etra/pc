#include "win32_window.h"

#include <dwmapi.h>
#include <flutter_windows.h>

#include "resource.h"

namespace {

/// Window attribute that enables dark mode window decorations.
///
/// Redefined in case the developer's machine has a Windows SDK older than
/// version 10.0.22000.0.
/// See: https://docs.microsoft.com/windows/win32/api/dwmapi/ne-dwmapi-dwmwindowattribute
#ifndef DWMWA_USE_IMMERSIVE_DARK_MODE
#define DWMWA_USE_IMMERSIVE_DARK_MODE 20
#endif

constexpr const wchar_t kWindowClassName[] = L"FLUTTER_RUNNER_WIN32_WINDOW";

/// Registry key for app theme preference.
///
/// A value of 0 indicates apps should use dark mode. A non-zero or missing
/// value indicates apps should use light mode.
constexpr const wchar_t kGetPreferredBrightnessRegKey[] =
  L"Software\\Microsoft\\Windows\\CurrentVersion\\Themes\\Personalize";
constexpr const wchar_t kGetPreferredBrightnessRegValue[] = L"AppsUseLightTheme";

// Where the window's last size and position are kept between launches.
constexpr const wchar_t kPlacementRegKey[] = L"Software\\Popcorn";
constexpr const wchar_t kPlacementRegValue[] = L"WindowPlacement";

// The number of Win32Window objects that currently exist.
static int g_active_window_count = 0;

// Remembers |hwnd|'s size, position and whether it's maximized — unless it's
// full screen (the player's, which takes its frame off: see
// window_full_screen.dart), whose bounds are the screen's, not the window's;
// or not shown yet (being created and put back where it was), which would
// overwrite what was saved before it's been read.
// The smallest window kept, in logical pixels: a little under the app's
// own minimum (WindowFullScreen.minimumWindowSize, 480 × 600), so a window
// that's at it passes after rounding.
constexpr int kMinKeptWidth = 440;
constexpr int kMinKeptHeight = 540;

// Whether |rect| (physical pixels) is on a screen and big enough to come
// back to: a window too small has no room to draw, so it never shows
// (Flutter shows it at its first frame) and every launch after is stuck.
bool UsablePlacement(const RECT& rect) {
  HMONITOR monitor = MonitorFromRect(&rect, MONITOR_DEFAULTTONULL);
  if (!monitor) return false;
  const double scale = FlutterDesktopGetDpiForMonitor(monitor) / 96.0;
  return rect.right - rect.left >= kMinKeptWidth * scale &&
         rect.bottom - rect.top >= kMinKeptHeight * scale;
}

void SavePlacement(HWND hwnd) {
  if (!hwnd || !IsWindowVisible(hwnd) ||
      !(GetWindowLongPtr(hwnd, GWL_STYLE) & WS_CAPTION)) {
    return;
  }
  WINDOWPLACEMENT placement{};
  placement.length = sizeof(placement);
  if (!GetWindowPlacement(hwnd, &placement)) return;
  if (!UsablePlacement(placement.rcNormalPosition)) return;
  // Minimized on closing: it comes back as it was before that.
  if (placement.showCmd == SW_SHOWMINIMIZED || placement.showCmd == SW_MINIMIZE) {
    placement.showCmd = (placement.flags & WPF_RESTORETOMAXIMIZED)
                            ? SW_SHOWMAXIMIZED
                            : SW_SHOWNORMAL;
  }
  RegSetKeyValue(HKEY_CURRENT_USER, kPlacementRegKey, kPlacementRegValue,
                 REG_BINARY, &placement, sizeof(placement));
}

// Where the window was last time, if it was saved and is still usable (on
// a screen now, and big enough).
bool LoadPlacement(WINDOWPLACEMENT* placement) {
  DWORD size = sizeof(*placement);
  return RegGetValue(HKEY_CURRENT_USER, kPlacementRegKey, kPlacementRegValue,
                     RRF_RT_REG_BINARY, nullptr, placement,
                     &size) == ERROR_SUCCESS &&
         size == sizeof(*placement) &&
         placement->length == sizeof(*placement) &&
         UsablePlacement(placement->rcNormalPosition);
}

// The window has closed, so the app is closing: it has [kCloseLimitMs] to
// end, then it ends itself. One that crashed or hung while closing stayed
// in the background, holding the one-Popcorn-at-a-time lock, so clicking
// Popcorn did nothing until it was ended in Task Manager (owner's PC, 4.9.1,
// 3 Dec 2026). Long enough for a crash report to be saved first.
constexpr DWORD kCloseLimitMs = 8000;

DWORD WINAPI EndProcessLater(LPVOID) {
  Sleep(kCloseLimitMs);
  TerminateProcess(GetCurrentProcess(), 0);
  return 0;
}

void EndSoonAfterClosing() {
  static bool started = false;
  if (started) return;
  started = true;
  if (HANDLE thread =
          CreateThread(nullptr, 0, EndProcessLater, nullptr, 0, nullptr)) {
    CloseHandle(thread);
  }
}

using EnableNonClientDpiScaling = BOOL __stdcall(HWND hwnd);

// Scale helper to convert logical scaler values to physical using passed in
// scale factor
int Scale(int source, double scale_factor) {
  return static_cast<int>(source * scale_factor);
}

// Dynamically loads the |EnableNonClientDpiScaling| from the User32 module.
// This API is only needed for PerMonitor V1 awareness mode.
void EnableFullDpiSupportIfAvailable(HWND hwnd) {
  HMODULE user32_module = LoadLibraryA("User32.dll");
  if (!user32_module) {
    return;
  }
  auto enable_non_client_dpi_scaling =
      reinterpret_cast<EnableNonClientDpiScaling*>(
          GetProcAddress(user32_module, "EnableNonClientDpiScaling"));
  if (enable_non_client_dpi_scaling != nullptr) {
    enable_non_client_dpi_scaling(hwnd);
  }
  FreeLibrary(user32_module);
}

}  // namespace

// Manages the Win32Window's window class registration.
class WindowClassRegistrar {
 public:
  ~WindowClassRegistrar() = default;

  // Returns the singleton registrar instance.
  static WindowClassRegistrar* GetInstance() {
    if (!instance_) {
      instance_ = new WindowClassRegistrar();
    }
    return instance_;
  }

  // Returns the name of the window class, registering the class if it hasn't
  // previously been registered.
  const wchar_t* GetWindowClass();

  // Unregisters the window class. Should only be called if there are no
  // instances of the window.
  void UnregisterWindowClass();

 private:
  WindowClassRegistrar() = default;

  static WindowClassRegistrar* instance_;

  bool class_registered_ = false;
};

WindowClassRegistrar* WindowClassRegistrar::instance_ = nullptr;

const wchar_t* WindowClassRegistrar::GetWindowClass() {
  if (!class_registered_) {
    WNDCLASS window_class{};
    window_class.hCursor = LoadCursor(nullptr, IDC_ARROW);
    window_class.lpszClassName = kWindowClassName;
    window_class.style = CS_HREDRAW | CS_VREDRAW;
    window_class.cbClsExtra = 0;
    window_class.cbWndExtra = 0;
    window_class.hInstance = GetModuleHandle(nullptr);
    window_class.hIcon =
        LoadIcon(window_class.hInstance, MAKEINTRESOURCE(IDI_APP_ICON));
    window_class.hbrBackground = 0;
    window_class.lpszMenuName = nullptr;
    window_class.lpfnWndProc = Win32Window::WndProc;
    RegisterClass(&window_class);
    class_registered_ = true;
  }
  return kWindowClassName;
}

void WindowClassRegistrar::UnregisterWindowClass() {
  UnregisterClass(kWindowClassName, nullptr);
  class_registered_ = false;
}

Win32Window::Win32Window() {
  ++g_active_window_count;
}

Win32Window::~Win32Window() {
  --g_active_window_count;
  Destroy();
}

bool Win32Window::Create(const std::wstring& title,
                         const Point& origin,
                         const Size& size) {
  Destroy();

  const wchar_t* window_class =
      WindowClassRegistrar::GetInstance()->GetWindowClass();

  // Where it was last time, if anywhere ([origin] and [size] the first
  // time). It's made there, at that size in pixels, on that screen: made
  // on the main screen and then moved, it changed screens, so Windows
  // rescaled it whenever their scaling differed (125% and 100% on the
  // owner's PC: 20% smaller at every launch on the second screen, until
  // too small to draw in, and then it never showed: 3 Dec 2026).
  WINDOWPLACEMENT saved{};
  const bool restore = LoadPlacement(&saved);
  int x, y, width, height;
  if (restore) {
    const RECT& rect = saved.rcNormalPosition;
    x = rect.left;
    y = rect.top;
    width = rect.right - rect.left;
    height = rect.bottom - rect.top;
  } else {
    const POINT target_point = {static_cast<LONG>(origin.x),
                                static_cast<LONG>(origin.y)};
    HMONITOR monitor =
        MonitorFromPoint(target_point, MONITOR_DEFAULTTONEAREST);
    const double scale_factor = FlutterDesktopGetDpiForMonitor(monitor) / 96.0;
    x = Scale(origin.x, scale_factor);
    y = Scale(origin.y, scale_factor);
    width = Scale(size.width, scale_factor);
    height = Scale(size.height, scale_factor);
  }

  HWND window = CreateWindow(window_class, title.c_str(), WS_OVERLAPPEDWINDOW,
                             x, y, width, height, nullptr, nullptr,
                             GetModuleHandle(nullptr), this);

  if (!window) {
    return false;
  }

  UpdateTheme(window);

  if (restore) {
    // Already on its screen; this settles the rest exactly (whether it
    // was maximized, and the size it goes back to from that), still hidden.
    show_maximized_ = saved.showCmd == SW_SHOWMAXIMIZED;
    saved.showCmd = SW_HIDE;
    saved.flags = 0;
    SetWindowPlacement(window, &saved);
  }

  return OnCreate();
}

bool Win32Window::Show() {
  return ShowWindow(window_handle_,
                    show_maximized_ ? SW_SHOWMAXIMIZED : SW_SHOWNORMAL);
}

// static
LRESULT CALLBACK Win32Window::WndProc(HWND const window,
                                      UINT const message,
                                      WPARAM const wparam,
                                      LPARAM const lparam) noexcept {
  if (message == WM_NCCREATE) {
    auto window_struct = reinterpret_cast<CREATESTRUCT*>(lparam);
    SetWindowLongPtr(window, GWLP_USERDATA,
                     reinterpret_cast<LONG_PTR>(window_struct->lpCreateParams));

    auto that = static_cast<Win32Window*>(window_struct->lpCreateParams);
    EnableFullDpiSupportIfAvailable(window);
    that->window_handle_ = window;
  } else if (Win32Window* that = GetThisFromHandle(window)) {
    return that->MessageHandler(window, message, wparam, lparam);
  }

  return DefWindowProc(window, message, wparam, lparam);
}

LRESULT
Win32Window::MessageHandler(HWND hwnd,
                            UINT const message,
                            WPARAM const wparam,
                            LPARAM const lparam) noexcept {
  switch (message) {
    // Its size and place, kept as they change (so a crash or a shutdown
    // doesn't lose them) and as it closes.
    case WM_EXITSIZEMOVE:
      SavePlacement(hwnd);
      break;

    case WM_DESTROY:
      SavePlacement(hwnd);
      if (quit_on_close_) EndSoonAfterClosing();
      window_handle_ = nullptr;
      Destroy();
      if (quit_on_close_) {
        PostQuitMessage(0);
      }
      return 0;

    case WM_DPICHANGED: {
      auto newRectSize = reinterpret_cast<RECT*>(lparam);
      LONG newWidth = newRectSize->right - newRectSize->left;
      LONG newHeight = newRectSize->bottom - newRectSize->top;

      SetWindowPos(hwnd, nullptr, newRectSize->left, newRectSize->top, newWidth,
                   newHeight, SWP_NOZORDER | SWP_NOACTIVATE);

      return 0;
    }
    case WM_SIZE: {
      // Maximized or restored with the title bar's button (no drag, so no
      // WM_EXITSIZEMOVE).
      if (wparam == SIZE_MAXIMIZED || wparam == SIZE_RESTORED) {
        SavePlacement(hwnd);
      }
      RECT rect = GetClientArea();
      if (child_content_ != nullptr) {
        // Size and position the child window.
        MoveWindow(child_content_, rect.left, rect.top, rect.right - rect.left,
                   rect.bottom - rect.top, TRUE);
      }
      return 0;
    }

    case WM_ACTIVATE:
      if (child_content_ != nullptr) {
        SetFocus(child_content_);
      }
      return 0;

    case WM_DWMCOLORIZATIONCOLORCHANGED:
      UpdateTheme(hwnd);
      return 0;
  }

  return DefWindowProc(window_handle_, message, wparam, lparam);
}

void Win32Window::Destroy() {
  OnDestroy();

  if (window_handle_) {
    DestroyWindow(window_handle_);
    window_handle_ = nullptr;
  }
  if (g_active_window_count == 0) {
    WindowClassRegistrar::GetInstance()->UnregisterWindowClass();
  }
}

Win32Window* Win32Window::GetThisFromHandle(HWND const window) noexcept {
  return reinterpret_cast<Win32Window*>(
      GetWindowLongPtr(window, GWLP_USERDATA));
}

void Win32Window::SetChildContent(HWND content) {
  child_content_ = content;
  SetParent(content, window_handle_);
  RECT frame = GetClientArea();

  MoveWindow(content, frame.left, frame.top, frame.right - frame.left,
             frame.bottom - frame.top, true);

  SetFocus(child_content_);
}

RECT Win32Window::GetClientArea() {
  RECT frame;
  GetClientRect(window_handle_, &frame);
  return frame;
}

HWND Win32Window::GetHandle() {
  return window_handle_;
}

void Win32Window::SetQuitOnClose(bool quit_on_close) {
  quit_on_close_ = quit_on_close;
}

bool Win32Window::OnCreate() {
  // No-op; provided for subclasses.
  return true;
}

void Win32Window::OnDestroy() {
  // No-op; provided for subclasses.
}

void Win32Window::UpdateTheme(HWND const window) {
  DWORD light_mode;
  DWORD light_mode_size = sizeof(light_mode);
  LSTATUS result = RegGetValue(HKEY_CURRENT_USER, kGetPreferredBrightnessRegKey,
                               kGetPreferredBrightnessRegValue,
                               RRF_RT_REG_DWORD, nullptr, &light_mode,
                               &light_mode_size);

  if (result == ERROR_SUCCESS) {
    BOOL enable_dark_mode = light_mode == 0;
    DwmSetWindowAttribute(window, DWMWA_USE_IMMERSIVE_DARK_MODE,
                          &enable_dark_mode, sizeof(enable_dark_mode));
  }
}
