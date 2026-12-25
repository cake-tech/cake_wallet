// Copyright 2021 Sony Corporation. All rights reserved.
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>

#include <cstdlib>
#include <iostream>
#include <memory>
#include <string>
#include <unistd.h>
#include <vector>

#include <flutter_daemon/background_runner.h>

#include "flutter/generated_plugin_registrant.h"
#include "flutter_embedder_options.h"
#include "flutter_window.h"

namespace {

// /proc/self/exe reports st_size 0 on this phone, so the buffer is fixed.
std::string ExecutableDirectory() {
  char buffer[4096];
  const ssize_t n = ::readlink("/proc/self/exe", buffer, sizeof(buffer) - 1);
  if (n <= 0 || static_cast<size_t>(n) == sizeof(buffer) - 1) {
    return "";
  }
  const std::string path(buffer, static_cast<size_t>(n));
  const auto slash = path.find_last_of('/');
  if (slash == std::string::npos || slash == 0) {
    return "";
  }
  return path.substr(0, slash);
}

std::vector<std::string> SailfishArguments(const std::string& bundle) {
  std::vector<std::string> args = {
      "cake_wallet",
      "--bundle=" + bundle,
      "--fullscreen",
      "--onscreen-keyboard",
      "--app-id=com.cakewallet",
      "--title=Cake Wallet",
  };
  if (const char* scale = std::getenv("FLUTTER_SCALE")) {
    if (scale[0] != '\0') {
      args.emplace_back(std::string("--force-scale-factor=") + scale);
    }
  }
  if (const char* background = std::getenv("FLUTTER_DAEMON_BACKGROUND_SYNC")) {
    if (background[0] != '\0') {
      args.emplace_back("--background-sync");
    }
  }
  return args;
}

std::vector<char*> ArgumentPointers(std::vector<std::string>& args) {
  std::vector<char*> argv;
  argv.reserve(args.size());
  for (auto& arg : args) {
    argv.push_back(&arg[0]);
  }
  return argv;
}

}  // namespace

int main(int argc, char** argv) {
  (void)argc;
  (void)argv;

  const std::string bundle = ExecutableDirectory();
  if (bundle.empty()) {
    std::cerr << "cake_wallet: failed to read /proc/self/exe" << std::endl;
    return 1;
  }

  auto args = SailfishArguments(bundle);
  auto pointers = ArgumentPointers(args);
  const int local_argc = static_cast<int>(pointers.size());
  char** local_argv = pointers.data();

  if (FlutterDaemonRunBackground(local_argc, local_argv, RegisterPlugins)) {
    return 0;
  }

  FlutterEmbedderOptions options;
  if (!options.Parse(local_argc, local_argv)) {
    return 0;
  }

  // Creates the Flutter project.
  const auto bundle_path = options.BundlePath();
  const std::wstring fl_path(bundle_path.begin(), bundle_path.end());
  flutter::DartProject project(fl_path);
  auto command_line_arguments = std::vector<std::string>();
  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  flutter::FlutterViewController::ViewProperties view_properties = {};
  view_properties.width = options.WindowWidth();
  view_properties.height = options.WindowHeight();
  view_properties.view_mode = options.WindowViewMode();
  view_properties.view_rotation = options.WindowRotation();
  view_properties.title = options.WindowTitle();
  view_properties.app_id = options.WindowAppID();
  view_properties.use_mouse_cursor = options.IsUseMouseCursor();
  view_properties.use_onscreen_keyboard = options.IsUseOnscreenKeyboard();
  view_properties.use_window_decoration = options.IsUseWindowDecoraation();
  view_properties.text_scale_factor = options.TextScaleFactor();
  view_properties.enable_high_contrast = options.EnableHighContrast();
  view_properties.force_scale_factor = options.IsForceScaleFactor();
  view_properties.scale_factor = options.ScaleFactor();
  view_properties.enable_vsync = options.EnableVsync();

  // The Flutter instance hosted by this window.
  FlutterWindow window(view_properties, project);
  if (!window.OnCreate()) {
    return 0;
  }
  window.Run();
  window.OnDestroy();

  return 0;
}
