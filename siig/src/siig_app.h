// siig - ReXGlue Recompiled Project
//
// Customize your app by overriding virtual hooks from rex::ReXApp.

#pragma once

#include <rex/rex_app.h>

#include <memory>

#include "overlay.h"

class SiigApp : public rex::ReXApp {
 public:
  using rex::ReXApp::ReXApp;

  static std::unique_ptr<rex::ui::WindowedApp> Create(
      rex::ui::WindowedAppContext& ctx) {
    return std::unique_ptr<SiigApp>(new SiigApp(ctx, "siig",
        PPCImageConfig));
  }

  // Display settings (src/display.cpp).
  void OnPostInitLogging() override;
  void OnPreSetup(rex::RuntimeConfig& config) override;
  void OnShutdown() override;
  void OnKeyDown(rex::ui::KeyEvent& e) override;
  void OnResize(rex::ui::UISetupEvent& e) override;

  // In-game settings menu + frame counter (src/overlay.cpp, wired up in display.cpp).
  void OnCreateDialogs(rex::ui::ImGuiDrawer* drawer) override;
  void OnPostSetup() override;
  std::unique_ptr<siig::Overlay> overlay_;

  // Last windowed (not fullscreen) size, saved to window.toml on exit.
  uint32_t windowed_width_ = 0;
  uint32_t windowed_height_ = 0;

  // Override virtual hooks for customization:
  // void OnPostInitLogging() override {}
  // void OnPreSetup(rex::RuntimeConfig& config) override {}
  // void OnLoadXexImage(std::string& xex_image) override {}
  // void OnPostSetup() override {}
  // void OnCreateDialogs(rex::ui::ImGuiDrawer* drawer) override {}
  // void OnShutdown() override {}
  // void OnConfigurePaths(rex::PathConfig& paths) override {}
};
