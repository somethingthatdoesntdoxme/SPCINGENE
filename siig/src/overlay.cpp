// In-game settings menu (F1, or Back+Start on a pad) and frame counter.
//
// The menu edits the same display.toml the Builder writes (next to siig.exe). Fullscreen,
// vsync and the frame counter apply at once; resolution, filter, anti-aliasing and the
// performance options apply the next time the game starts. While the menu is open the
// game gets no input (see SiigApp::OnPostSetup).

#include "overlay.h"

#include <rex/cvar.h>
#include <rex/filesystem.h>
#include <rex/input/input.h>
#include <rex/kernel/swap_count.h>
#include <rex/logging.h>
#include <rex/ui/window.h>
#include <rex/ui/windowed_app_context.h>

#include <fmt/format.h>
#include <imgui.h>

#include <algorithm>
#include <array>
#include <chrono>
#include <ctime>
#include <filesystem>
#include <fstream>
#include <string>
#include <vector>

REXCVAR_DEFINE_BOOL(siig_show_fps, false, "SIIG", "Show the frame counter (F2 toggles it)")
    .lifecycle(rex::cvar::Lifecycle::kHotReload);

namespace siig {
namespace {

using namespace rex::input;  // X_INPUT_GAMEPAD_* button bits


// Benchmark state (frames arrive on the game's thread, the overlay reads on the UI thread).
struct Benchmark {
  std::mutex mutex;
  bool running = false;
  bool has_result = false;
  double seconds = 60;
  std::chrono::steady_clock::time_point start, last;
  std::vector<float> frame_ms;
  std::string result;               // shown on screen
  std::chrono::steady_clock::time_point result_until;
};
Benchmark g_bench;
thread_local bool t_menu_reading = false;

using Clock = std::chrono::steady_clock;

struct Choice {
  const char* value;
  const char* label;
};
constexpr std::array<Choice, 4> kPresets = {{{"Desktop", "Desktop"},
                                             {"Handheld", "Handheld"},
                                             {"Low power", "Low power"},
                                             {"Custom", "Custom"}}};
constexpr std::array<Choice, 5> kResolutions = {{{"auto", "Auto"},
                                                 {"1", "1x  (1280x720)"},
                                                 {"2", "2x  (2560x1440)"},
                                                 {"3", "3x  (3840x2160)"},
                                                 {"4", "4x  (5120x2880)"}}};
constexpr std::array<Choice, 3> kFilters = {
    {{"bilinear", "Bilinear"}, {"cas", "CAS sharpening"}, {"fsr", "FSR upscaling"}}};
constexpr std::array<Choice, 3> kAa = {
    {{"none", "Off"}, {"fxaa", "FXAA"}, {"fxaa_extreme", "FXAA (strong)"}}};

template <size_t N>
int IndexOf(const std::array<Choice, N>& list, const std::string& v) {
  for (size_t i = 0; i < N; ++i) {
    if (v == list[i].value) return int(i);
  }
  return 0;
}
template <size_t N>
const char* LabelOf(const std::array<Choice, N>& list, const std::string& v) {
  return list[IndexOf(list, v)].label;
}
template <size_t N>
std::string Step(const std::array<Choice, N>& list, const std::string& v, int dir) {
  int i = (IndexOf(list, v) + dir + int(N)) % int(N);
  return list[i].value;
}

enum Item {
  kPreset, kResolution, kFilter, kAntiAlias, kFullscreen, kVsync, kFps, kBench, kQuit, kClose,
  kCount
};

std::filesystem::path DisplayToml() {
  return rex::filesystem::GetExecutableFolder() / "display.toml";
}

std::string Trim(std::string s) {
  auto b = s.find_first_not_of(" \t\r\n\"");
  auto e = s.find_last_not_of(" \t\r\n\"");
  return b == std::string::npos ? "" : s.substr(b, e - b + 1);
}

}  // namespace

void FinishBenchmarkLocked(Clock::time_point now);

// The game presents through VdSwap; the runtime counts those. We sample the count once per
// host (UI) frame. When several game frames landed since the last sample, the time is split
// evenly between them, which is exact enough for averages and lows.
void PollGuestFrames() {
  static uint64_t last_count = rex::kernel::GetGuestSwapCount();
  uint64_t count = rex::kernel::GetGuestSwapCount();
  uint64_t n = count - last_count;
  last_count = count;
  std::lock_guard<std::mutex> lock(g_bench.mutex);
  if (!g_bench.running || n == 0) return;
  auto now = Clock::now();
  if (g_bench.last == Clock::time_point{}) {
    g_bench.start = g_bench.last = now;  // first game frame starts the clock
    return;
  }
  float each = float(std::chrono::duration<double, std::milli>(now - g_bench.last).count() / double(n));
  for (uint64_t i = 0; i < n; ++i) g_bench.frame_ms.push_back(each);
  g_bench.last = now;
  if (std::chrono::duration<double>(now - g_bench.start).count() >= g_bench.seconds) {
    FinishBenchmarkLocked(now);
  }
}

void StartBenchmark(int seconds) {
  std::lock_guard<std::mutex> lock(g_bench.mutex);
  g_bench.running = true;
  g_bench.has_result = false;
  g_bench.seconds = seconds;
  g_bench.frame_ms.clear();
  g_bench.frame_ms.reserve(size_t(seconds) * 150);
  g_bench.start = g_bench.last = Clock::time_point{};
  REXLOG_INFO("benchmark: recording {} s of play", seconds);
}

void FinishBenchmarkLocked(Clock::time_point now) {
  g_bench.running = false;
  auto& v = g_bench.frame_ms;
  if (v.empty()) return;
  double total = std::chrono::duration<double>(now - g_bench.start).count();
  double avg_fps = double(v.size()) / total;
  std::vector<float> sorted = v;
  std::sort(sorted.begin(), sorted.end());
  float p99 = sorted[std::min(sorted.size() - 1, size_t(double(sorted.size()) * 0.99))];
  float worst = sorted.back();
  // Share of play time spent in frames slower than 50 fps (time-weighted, so a burst of
  // quick frames can't hide a stall).
  double slow_ms = 0, all_ms = 0;
  for (float ms : v) {
    all_ms += ms;
    if (ms > 20.0f) slow_ms += ms;
  }
  double slow_pct = all_ms > 0 ? 100.0 * slow_ms / all_ms : 0.0;

  auto q = [](const char* name) { return rex::cvar::Query<std::string>(name); };
  int scale = rex::cvar::Query<int32_t>("draw_resolution_scale_x");
  g_bench.result = fmt::format(
      "Benchmark ({:.0f} s): {:.1f} fps average, {:.1f} fps 1% low, worst frame {:.1f} ms, "
      "{:.0f}% of the time below 50 fps",
      total, avg_fps, p99 > 0 ? 1000.0 / p99 : 0.0, worst, slow_pct);
  g_bench.has_result = true;
  g_bench.result_until = now + std::chrono::seconds(20);
  REXLOG_INFO("{}", g_bench.result);

  auto path = rex::filesystem::GetExecutableFolder() / "logs" / "benchmark.txt";
  std::filesystem::create_directories(path.parent_path());
  bool fresh = !std::filesystem::exists(path);
  std::ofstream out(path, std::ios::app);
  if (fresh) {
    out << "# date time | scale | filter | aa | fast RTs | avg fps | 1% low fps | worst ms | % time below 50 fps\n";
  }
  std::time_t t = std::time(nullptr);
  char when[32];
  std::strftime(when, sizeof(when), "%Y-%m-%d %H:%M", std::localtime(&t));
  out << fmt::format("{} | {}x | {} | {} | {} | {:.1f} | {:.1f} | {:.1f} | {:.1f}\n", when, scale,
                     q("present_effect"), q("swap_post_effect"),
                     rex::cvar::Query<bool>("siig_fast_render_targets") ? "on" : "off", avg_fps,
                     p99 > 0 ? 1000.0 / p99 : 0.0, worst, slow_pct);
}
bool MenuIsReadingInput() { return t_menu_reading; }

Overlay::Overlay(rex::ui::ImGuiDrawer* drawer, rex::ui::Window* window)
    : ImGuiDialog(drawer), window_(window) {
  LoadSettings();
}

void Overlay::LoadSettings() {
  Settings s;
  s.fullscreen = rex::cvar::Query<bool>("fullscreen");
  s.vsync = rex::cvar::Query<bool>("vsync");
  s.show_fps = REXCVAR_GET(siig_show_fps);
  std::ifstream in(DisplayToml());
  std::string line;
  while (std::getline(in, line)) {
    if (line.rfind("# preset =", 0) == 0) {
      s.preset = Trim(line.substr(10));
      continue;
    }
    if (line.empty() || line[0] == '#') continue;
    auto eq = line.find('=');
    if (eq == std::string::npos) continue;
    std::string k = Trim(line.substr(0, eq)), v = Trim(line.substr(eq + 1));
    if (k == "siig_resolution") s.resolution = v;
    else if (k == "siig_auto_scale_max") s.auto_max = std::clamp(std::atoi(v.c_str()), 1, 4);
    else if (k == "present_effect") s.filter = v;
    else if (k == "swap_post_effect") s.aa = v;
    else if (k == "siig_remember_window") s.remember_window = v == "true";
    else if (k == "siig_fast_render_targets") s.fast_render_targets = v == "true";
    else if (k == "readback_memexport") s.readback_memexport = v == "true";
  }
  settings_ = s;
}

void Overlay::SaveSettings() {
  const Settings& s = settings_;
  auto b = [](bool x) { return x ? "true" : "false"; };
  std::ofstream out(DisplayToml(), std::ios::trunc);
  out << "# Written by the SPCINGENE Builder (Display settings). Edit here or in the Builder.\n"
      << "# preset = " << s.preset << "\n"
      << "siig_resolution = \"" << s.resolution << "\"\n"
      << "siig_auto_scale_max = " << s.auto_max << "\n"
      << "present_effect = \"" << s.filter << "\"\n"
      << "swap_post_effect = \"" << s.aa << "\"\n"
      << "vsync = " << b(s.vsync) << "\n"
      << "fullscreen = " << b(s.fullscreen) << "\n"
      << "siig_remember_window = " << b(s.remember_window) << "\n"
      << "siig_show_fps = " << b(s.show_fps) << "\n"
      << "siig_fast_render_targets = " << b(s.fast_render_targets) << "\n"
      << "readback_memexport = " << b(s.readback_memexport) << "\n";
  REXLOG_INFO("overlay: saved display settings (preset {})", s.preset);
}

void Overlay::ApplyPreset(const std::string& name) {
  Settings& s = settings_;
  s.preset = name;
  if (name == "Desktop") {
    s.resolution = "auto"; s.auto_max = 4; s.filter = "cas"; s.aa = "none"; s.vsync = true;
    s.fast_render_targets = false; s.readback_memexport = true;
  } else if (name == "Handheld") {
    s.resolution = "auto"; s.auto_max = 1; s.filter = "fsr"; s.aa = "none"; s.vsync = true;
    s.fast_render_targets = true;
  } else if (name == "Low power") {
    s.resolution = "1"; s.auto_max = 1; s.filter = "fsr"; s.aa = "none"; s.vsync = true;
    s.fast_render_targets = true;
  }
}

void Overlay::ToggleMenu() {
  std::lock_guard<std::mutex> lock(mutex_);
  if (menu_open_) {
    if (dirty_) SaveSettings();
    dirty_ = false;
    menu_open_ = false;
  } else {
    LoadSettings();
    saved_ = settings_;
    selected_ = 0;
    menu_open_ = true;
  }
}

void Overlay::ChangeItem(int item, int dir) {
  Settings& s = settings_;
  bool to_custom = true;
  switch (item) {
    case kPreset:
      ApplyPreset(Step(kPresets, s.preset, dir));
      if (s.preset == "Custom") { /* keep current values */ }
      to_custom = false;
      // Vsync is live.
      rex::cvar::SetFlagByName("vsync", s.vsync ? "true" : "false");
      break;
    case kResolution:
      s.resolution = Step(kResolutions, s.resolution, dir);
      if (s.resolution == "auto") s.auto_max = 4;
      break;
    case kFilter: s.filter = Step(kFilters, s.filter, dir); break;
    case kAntiAlias: s.aa = Step(kAa, s.aa, dir); break;
    case kFullscreen: {
      s.fullscreen = !s.fullscreen;
      to_custom = false;
      bool fs = s.fullscreen;
      auto* w = window_;
      w->app_context().CallInUIThreadDeferred([w, fs]() { w->SetFullscreen(fs); });
      break;
    }
    case kVsync:
      s.vsync = !s.vsync;
      rex::cvar::SetFlagByName("vsync", s.vsync ? "true" : "false");
      break;
    case kFps:
      s.show_fps = !s.show_fps;
      to_custom = false;
      rex::cvar::SetFlagByName("siig_show_fps", s.show_fps ? "true" : "false");
      break;
    default: return;
  }
  if (to_custom) s.preset = "Custom";
  dirty_ = true;
}

namespace {
int64_t NowMs() {
  return std::chrono::duration_cast<std::chrono::milliseconds>(Clock::now().time_since_epoch())
      .count();
}
}  // namespace

void Overlay::HandleKey(Key key, bool from_keyboard) {
  if (!menu_open_) return;
  if (from_keyboard) last_key_ms_ = NowMs();
  bool close = false, quit = false;
  {
    std::lock_guard<std::mutex> lock(mutex_);
    switch (key) {
      case Key::kUp: selected_ = (selected_ + kCount - 1) % kCount; break;
      case Key::kDown: selected_ = (selected_ + 1) % kCount; break;
      case Key::kLeft: ChangeItem(selected_, -1); break;
      case Key::kRight: ChangeItem(selected_, 1); break;
      case Key::kAccept:
        if (selected_ == kClose) {
          close = true;
        } else if (selected_ == kQuit) {
          close = true;
          quit = true;
        } else if (selected_ == kBench) {
          StartBenchmark(60);
          close = true;
        } else {
          ChangeItem(selected_, 1);
        }
        break;
      case Key::kBack: close = true; break;
    }
  }
  if (close) ToggleMenu();
  if (quit) {
    // Closing the window shuts the game down cleanly (saves the window size too).
    auto* w = window_;
    w->app_context().CallInUIThreadDeferred([w]() { w->RequestClose(); });
  }
}

void Overlay::PollPad() {
  if (!pad_reader_) return;
  uint16_t buttons = 0;
  int16_t lx = 0, ly = 0;
  t_menu_reading = true;
  bool ok = pad_reader_(&buttons, &lx, &ly);
  t_menu_reading = false;
  if (!ok) {
    last_buttons_ = 0;
    return;
  }
  uint16_t pressed = buttons & ~last_buttons_;
  constexpr uint16_t kCombo = X_INPUT_GAMEPAD_BACK | X_INPUT_GAMEPAD_START;
  bool combo_now = (buttons & kCombo) == kCombo;
  bool combo_before = (last_buttons_ & kCombo) == kCombo;
  last_buttons_ = buttons;
  if (combo_now && !combo_before) {
    ToggleMenu();
    return;
  }
  if (!menu_open_) return;
  // Keyboard-as-controller echo of a key the menu already handled.
  if (NowMs() - last_key_ms_.load() < 400) return;

  if (pressed & X_INPUT_GAMEPAD_DPAD_UP) HandleKey(Key::kUp);
  if (pressed & X_INPUT_GAMEPAD_DPAD_DOWN) HandleKey(Key::kDown);
  if (pressed & X_INPUT_GAMEPAD_DPAD_LEFT) HandleKey(Key::kLeft);
  if (pressed & X_INPUT_GAMEPAD_DPAD_RIGHT) HandleKey(Key::kRight);
  if (pressed & X_INPUT_GAMEPAD_A) HandleKey(Key::kAccept);
  if (pressed & X_INPUT_GAMEPAD_B) HandleKey(Key::kBack);

  // Left stick acts as a d-pad, with key repeat.
  constexpr int kDead = 16000;
  int dir = ly > kDead ? 1 : ly < -kDead ? 2 : lx < -kDead ? 3 : lx > kDead ? 4 : 0;
  double now = ImGui::GetTime();
  if (dir == 0) {
    stick_dir_ = 0;
  } else if (dir != stick_dir_ || now >= stick_next_) {
    stick_next_ = now + (dir != stick_dir_ ? 0.35 : 0.15);
    stick_dir_ = dir;
    HandleKey(dir == 1 ? Key::kUp : dir == 2 ? Key::kDown : dir == 3 ? Key::kLeft : Key::kRight);
  }
}

void Overlay::OnDraw(ImGuiIO& io) {
  PollGuestFrames();
  PollPad();
  // ImGui's default font is small; aim for roughly 20 px text at 720p.
  float scale = std::max(1.0f, io.DisplaySize.y / 720.0f) * 1.5f;
  if (REXCVAR_GET(siig_show_fps)) DrawFps(scale);
  DrawBenchmark(scale);
  if (menu_open_) {
    std::lock_guard<std::mutex> lock(mutex_);
    DrawMenu(io, scale);
  }
}

void Overlay::DrawFps(float scale) {
  static Clock::time_point last_time = Clock::now();
  static uint64_t last_frames = rex::kernel::GetGuestSwapCount();
  static float fps = 0, ms = 0;
  auto now = Clock::now();
  double dt = std::chrono::duration<double>(now - last_time).count();
  if (dt >= 1.0) {
    uint64_t frames = rex::kernel::GetGuestSwapCount();
    double n = double(frames - last_frames);
    fps = float(n / dt);
    ms = n > 0 ? float(dt * 1000.0 / n) : 0.0f;
    last_frames = frames;
    last_time = now;
  }
  ImGui::SetNextWindowPos(ImVec2(ImGui::GetIO().DisplaySize.x - 8 * scale, 8 * scale),
                          ImGuiCond_Always, ImVec2(1, 0));
  ImGui::SetNextWindowBgAlpha(0.45f);
  ImGuiWindowFlags flags = ImGuiWindowFlags_NoDecoration | ImGuiWindowFlags_NoInputs |
                           ImGuiWindowFlags_AlwaysAutoResize | ImGuiWindowFlags_NoSavedSettings |
                           ImGuiWindowFlags_NoFocusOnAppearing | ImGuiWindowFlags_NoNav;
  if (ImGui::Begin("##siig_fps", nullptr, flags)) {
    ImGui::SetWindowFontScale(scale);
    ImVec4 col = fps >= 58 ? ImVec4(0.6f, 1, 0.6f, 1) : fps >= 45 ? ImVec4(1, 0.9f, 0.4f, 1)
                                                                   : ImVec4(1, 0.5f, 0.5f, 1);
    ImGui::TextColored(col, "%.0f fps  %.1f ms", fps, ms);
  }
  ImGui::End();
}

void Overlay::DrawBenchmark(float scale) {
  std::string text;
  ImVec4 col(1, 1, 1, 1);
  {
    std::lock_guard<std::mutex> lock(g_bench.mutex);
    if (g_bench.running) {
      double t = g_bench.start == Clock::time_point{}
                     ? 0.0
                     : std::chrono::duration<double>(Clock::now() - g_bench.start).count();
      text = fmt::format("Benchmark: recording, {:.0f} s left (play normally)",
                         std::max(0.0, g_bench.seconds - t));
      col = ImVec4(1, 0.85f, 0.4f, 1);
    } else if (g_bench.has_result && Clock::now() < g_bench.result_until) {
      text = g_bench.result + "  (saved to logs/benchmark.txt)";
      col = ImVec4(0.6f, 1, 0.6f, 1);
    }
  }
  if (text.empty()) return;
  ImGui::SetNextWindowPos(
      ImVec2(ImGui::GetIO().DisplaySize.x * 0.5f, ImGui::GetIO().DisplaySize.y - 8 * scale),
      ImGuiCond_Always, ImVec2(0.5f, 1));
  ImGui::SetNextWindowBgAlpha(0.6f);
  ImGuiWindowFlags flags = ImGuiWindowFlags_NoDecoration | ImGuiWindowFlags_NoInputs |
                           ImGuiWindowFlags_AlwaysAutoResize | ImGuiWindowFlags_NoSavedSettings |
                           ImGuiWindowFlags_NoFocusOnAppearing | ImGuiWindowFlags_NoNav;
  if (ImGui::Begin("##siig_bench", nullptr, flags)) {
    ImGui::SetWindowFontScale(scale * 0.8f);
    ImGui::TextColored(col, "%s", text.c_str());
  }
  ImGui::End();
}

void Overlay::DrawMenu(ImGuiIO& io, float scale) {
  const Settings& s = settings_;
  ImGui::SetNextWindowPos(ImVec2(io.DisplaySize.x * 0.5f, io.DisplaySize.y * 0.5f),
                          ImGuiCond_Always, ImVec2(0.5f, 0.5f));
  ImGui::SetNextWindowSize(ImVec2(470 * scale, 0), ImGuiCond_Always);
  ImGui::SetNextWindowBgAlpha(0.92f);
  ImGuiWindowFlags flags = ImGuiWindowFlags_NoCollapse | ImGuiWindowFlags_NoResize |
                           ImGuiWindowFlags_NoMove | ImGuiWindowFlags_NoSavedSettings |
                           ImGuiWindowFlags_NoNav | ImGuiWindowFlags_NoInputs;
  if (!ImGui::Begin("SPCINGENE settings", nullptr, flags)) {
    ImGui::End();
    return;
  }
  ImGui::SetWindowFontScale(scale);

  auto on = [](bool v) { return v ? "On" : "Off"; };
  struct Row {
    const char* name;
    std::string value;
    bool restart;  // changed from the running value and only applies after a restart
  };
  Row rows[kCount] = {
      {"Preset", s.preset, false},
      {"Internal resolution", LabelOf(kResolutions, s.resolution),
       s.resolution != saved_.resolution},
      {"Scaling filter", LabelOf(kFilters, s.filter), s.filter != saved_.filter},
      {"Anti-aliasing", LabelOf(kAa, s.aa), s.aa != saved_.aa},
      {"Fullscreen", on(s.fullscreen), false},
      {"Vsync", on(s.vsync), false},
      {"Frame counter", on(s.show_fps), false},
      {"Benchmark (60 s)", "Start", false},
      {"Quit game", "", false},
      {"Close", "", false},
  };
  bool any_restart = s.fast_render_targets != saved_.fast_render_targets ||
                     s.readback_memexport != saved_.readback_memexport;
  for (int i = 0; i < kCount; ++i) {
    bool sel = i == selected_;
    ImVec4 col = sel ? ImVec4(1, 1, 1, 1) : ImVec4(0.65f, 0.65f, 0.65f, 1);
    if (i == kQuit) ImGui::Separator();
    ImGui::TextColored(col, "%s %s", sel ? ">" : " ", rows[i].name);
    if (!rows[i].value.empty()) {
      ImGui::SameLine(200 * scale);
      ImGui::TextColored(col, "%s %s %s%s", sel ? "<" : " ", rows[i].value.c_str(),
                         sel ? ">" : " ", rows[i].restart ? "  *" : "");
    }
    any_restart |= rows[i].restart;
  }
  ImGui::Separator();
  if (any_restart) {
    ImGui::TextColored(ImVec4(1, 0.85f, 0.4f, 1), "* Applies the next time you start the game.");
  }
  ImGui::TextDisabled("Up/Down choose, Left/Right change, A/Enter, B/Esc closes");
  ImGui::End();
}

}  // namespace siig
