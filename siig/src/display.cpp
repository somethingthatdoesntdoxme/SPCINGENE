// Display settings for the PC port.
//
// Settings come from three TOML files next to siig.exe, loaded in this order
// (later wins), after the SDK's own siig.toml:
//   display.toml - written by the SPCINGENE Builder's Display panel
//   window.toml  - written by the game on exit: last window size
//
// siig_resolution picks the internal render scale. The game always draws
// 1280x720; "auto" renders at the smallest whole multiple of that which
// covers the screen height (2x for 1080p/1440p, 3x for 4K), capped by
// siig_auto_scale_max so low-power presets can hold it at 1x.

#include "generated/default/siig_init.h"

#include "siig_app.h"

#include <rex/cvar.h>
#include <rex/filesystem.h>
#include <rex/logging.h>
#include <rex/ui/keybinds.h>
#include <rex/ui/ui_event.h>
#include <rex/ui/virtual_key.h>
#include <rex/ui/window.h>

#include <algorithm>
#include <cstdint>
#include <filesystem>
#include <fstream>
#include <string>

#if defined(_WIN32)
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>
#else
#include <X11/Xlib.h>
#endif

REXCVAR_DEFINE_STRING(siig_resolution, "auto", "SIIG",
                      "Internal resolution: auto, 1, 2, 3 or 4 (multiples of 1280x720)")
    .allowed({"auto", "1", "2", "3", "4"})
    .lifecycle(rex::cvar::Lifecycle::kRequiresRestart);

REXCVAR_DEFINE_INT32(siig_auto_scale_max, 4, "SIIG",
                     "Highest scale 'auto' may pick (1 keeps weak GPUs at native 720p)")
    .range(1, 4)
    .lifecycle(rex::cvar::Lifecycle::kRequiresRestart);

REXCVAR_DEFINE_BOOL(siig_remember_window, true, "SIIG",
                    "Save the window size on exit and reuse it next time")
    .lifecycle(rex::cvar::Lifecycle::kHotReload);

namespace {

constexpr uint32_t kGameHeight = 720;

struct DisplayInfo {
  uint32_t width = 0;   // physical pixels
  uint32_t height = 0;
  uint32_t dpi = 96;
};

DisplayInfo QueryPrimaryDisplay() {
  DisplayInfo info;
#if defined(_WIN32)
  DEVMODEW mode{};
  mode.dmSize = sizeof(mode);
  if (EnumDisplaySettingsW(nullptr, ENUM_CURRENT_SETTINGS, &mode)) {
    info.width = mode.dmPelsWidth;
    info.height = mode.dmPelsHeight;
  }
  // GetDpiForSystem is Windows 10 1607+; look it up so older SDK headers still build.
  using GetDpiForSystemFn = UINT(WINAPI*)();
  if (auto fn = reinterpret_cast<GetDpiForSystemFn>(
          GetProcAddress(GetModuleHandleW(L"user32.dll"), "GetDpiForSystem"))) {
    if (UINT dpi = fn()) info.dpi = dpi;
  }
#else
  if (Display* d = XOpenDisplay(nullptr)) {
    int screen = DefaultScreen(d);
    info.width = uint32_t(DisplayWidth(d, screen));
    info.height = uint32_t(DisplayHeight(d, screen));
    XCloseDisplay(d);
  }
#endif
  return info;
}

std::filesystem::path ExeFile(const char* name) {
  return rex::filesystem::GetExecutableFolder() / name;
}

void SetFlag(const char* name, const std::string& value) {
  if (!rex::cvar::SetFlagByName(name, value)) {
    REXLOG_WARN("display: couldn't set {} = {}", name, value);
  }
}

}  // namespace

void SiigApp::OnPostInitLogging() {
  for (const char* name : {"display.toml", "window.toml"}) {
    auto path = ExeFile(name);
    if (std::filesystem::exists(path)) {
      rex::cvar::LoadConfig(path);
      REXLOG_INFO("display: loaded {}", name);
    }
  }
}

void SiigApp::OnPreSetup(rex::RuntimeConfig& config) {
  (void)config;
  DisplayInfo display = QueryPrimaryDisplay();
  uint32_t screen_h = display.height ? display.height : 1080;

  // Internal resolution.
  std::string res = REXCVAR_GET(siig_resolution);
  uint32_t scale;
  if (res == "auto") {
    scale = (screen_h + kGameHeight - 1) / kGameHeight;
    uint32_t cap = uint32_t(REXCVAR_GET(siig_auto_scale_max));
#if !defined(_WIN32)
    // Vulkan's scaled-resolve buffer needs 4.6 GB of address space at 3x, which
    // some drivers refuse (fatal at startup). Auto stays at 2x unless asked.
    if (!rex::cvar::HasNonDefaultValue("siig_auto_scale_max")) cap = std::min<uint32_t>(cap, 2);
#endif
    scale = std::clamp<uint32_t>(scale, 1, cap);
  } else {
    scale = uint32_t(std::clamp(std::stoi(res), 1, 4));
  }
  SetFlag("draw_resolution_scale_x", std::to_string(scale));
  SetFlag("draw_resolution_scale_y", std::to_string(scale));
  REXLOG_INFO("display: screen {}x{}, resolution={} -> {}x internal ({}x{})", display.width,
              display.height, res, scale, 1280 * scale, 720 * scale);

  // First-run window size: 16:9, about 5/6 of the screen height, in logical
  // pixels (Windows scales windows by the desktop DPI setting).
  if (rex::cvar::Query<int32_t>("window_width") == 0 &&
      rex::cvar::Query<int32_t>("window_height") == 0 && display.height) {
    uint32_t logical_h = display.height * 96 / std::max<uint32_t>(display.dpi, 96);
    uint32_t h = std::max<uint32_t>(720, logical_h * 5 / 6 / 9 * 9);
    if (h > logical_h) h = std::max<uint32_t>(360, logical_h / 9 * 9 - 90);
    SetFlag("window_width", std::to_string(h * 16 / 9));
    SetFlag("window_height", std::to_string(h));
  }
}

void SiigApp::OnKeyDown(rex::ui::KeyEvent& e) {
  bool alt_enter = e.virtual_key() == rex::ui::VirtualKey::kReturn && e.is_alt_pressed();
  bool f11 = e.virtual_key() == rex::ui::VirtualKey::kF11;
  if ((alt_enter || f11) && !e.prev_state() && window()) {
    window()->SetFullscreen(!window()->IsFullscreen());
    REXLOG_INFO("display: fullscreen {}", window()->IsFullscreen() ? "on" : "off");
    e.set_handled(true);
    return;
  }
  rex::ui::ProcessKeyEvent(e);  // what ReXApp::OnKeyDown does (it is private)
}

void SiigApp::OnResize(rex::ui::UISetupEvent& e) {
  (void)e;
  auto* w = window();
  if (!w || w->IsFullscreen()) return;
  uint32_t width = w->GetActualLogicalWidth();
  uint32_t height = w->GetActualLogicalHeight();
  if (width >= 320 && height >= 180) {
    windowed_width_ = width;
    windowed_height_ = height;
  }
}

void SiigApp::OnShutdown() {
  if (!REXCVAR_GET(siig_remember_window) || !windowed_width_ || !windowed_height_) return;
  std::ofstream out(ExeFile("window.toml"), std::ios::trunc);
  out << "# Written by the game when it closes: the last window size.\n"
      << "# Delete this file to go back to the default size.\n"
      << "window_width = " << windowed_width_ << "\n"
      << "window_height = " << windowed_height_ << "\n";
}
