// In-game settings menu and frame counter (src/overlay.cpp).
#pragma once

#include <rex/ui/imgui_dialog.h>

#include <atomic>
#include <cstdint>
#include <mutex>
#include <string>

namespace rex::ui {
class Window;
}

namespace siig {

// Polls the runtime's VdSwap counter (once per UI frame) and feeds the benchmark.
void PollGuestFrames();

// Benchmark: records frame times for `seconds` of play, then shows and logs the result.
void StartBenchmark(int seconds = 60);

// True while the menu is reading the controller itself, so the input gate lets the
// read through even though the game's input is switched off.
bool MenuIsReadingInput();

class Overlay : public rex::ui::ImGuiDialog {
 public:
  enum class Key { kUp, kDown, kLeft, kRight, kAccept, kBack };

  Overlay(rex::ui::ImGuiDrawer* drawer, rex::ui::Window* window);

  bool menu_open() const { return menu_open_.load(); }
  void ToggleMenu();
  // from_keyboard: with keyboard-as-controller on, the same key also shows up in the
  // controller read a moment later; those presses are ignored for a short while.
  void HandleKey(Key key, bool from_keyboard = false);

  // Set by the app: reads the controller (user 0) bypassing the input gate.
  // Returns false when no pad is connected.
  using PadReader = bool (*)(uint16_t* buttons, int16_t* lx, int16_t* ly);
  void set_pad_reader(PadReader reader) { pad_reader_ = reader; }

 protected:
  void OnDraw(ImGuiIO& io) override;

 private:
  struct Settings {
    std::string preset = "Desktop";
    std::string resolution = "auto";
    int auto_max = 4;
    std::string filter = "cas";
    std::string aa = "none";
    bool fullscreen = false;
    bool vsync = true;
    bool show_fps = false;
    bool remember_window = true;
    bool fast_render_targets = false;  // H.3: lighter render-target emulation
    bool readback_memexport = true;    // H.4: off = no CPU waits on GPU memexport
  };

  void PollPad();
  void LoadSettings();
  void SaveSettings();
  void ApplyPreset(const std::string& name);
  void ChangeItem(int item, int dir);
  void DrawFps(float scale);
  void DrawBenchmark(float scale);
  void DrawMenu(ImGuiIO& io, float scale);

  rex::ui::Window* window_;
  PadReader pad_reader_ = nullptr;
  std::atomic<bool> menu_open_{false};
  std::mutex mutex_;
  Settings settings_;
  Settings saved_;  // as it was when the menu opened (to spot restart-only changes)
  int selected_ = 0;
  bool dirty_ = false;
  uint16_t last_buttons_ = 0;
  int stick_dir_ = 0;      // -1 up, 1 down, 0 centred (with repeat timing)
  double stick_next_ = 0;  // seconds
  std::atomic<int64_t> last_key_ms_{-100000};
};

}  // namespace siig
