// This file is a part of media_kit
// (https://github.com/media-kit/media-kit).
//
// Copyright © 2021 & onwards, Hitesh Kumar Saini <saini123hitesh@gmail.com>.
// All rights reserved.
// Use of this source code is governed by MIT license that can be found in the
// LICENSE file.

#ifndef VIDEO_OUTPUT_H_
#define VIDEO_OUTPUT_H_

#include <optional>

#include <client.h>
#include <render.h>
#include <render_gl.h>

#include <atomic>
#include <future>
#include <memory>
#include <mutex>

#include <flutter/method_channel.h>
#include <flutter/plugin_registrar_windows.h>
#include <flutter/standard_method_codec.h>

#include "angle_surface_manager.h"
#include "thread_pool.h"

typedef struct _VideoOutputConfiguration {
  std::optional<int64_t> width;
  std::optional<int64_t> height;
  bool enable_hardware_acceleration;

  _VideoOutputConfiguration(std::optional<int64_t> width = std::nullopt,
                            std::optional<int64_t> height = std::nullopt,
                            bool enable_hardware_acceleration = true)
      : width(width),
        height(height),
        enable_hardware_acceleration(enable_hardware_acceleration) {}
} VideoOutputConfiguration;

// What Flutter shows, for one size of picture: everything it needs, so it can
// go on being shown while the next size is made ready.
struct VideoOutputTexture {
  int64_t id = 0;
  int64_t width = 0;
  int64_t height = 0;
  std::unique_ptr<flutter::TextureVariant> variant;
  // H/W
  std::shared_ptr<SurfaceFrame> frame;
  FlutterDesktopGpuSurfaceDescriptor surface = {};
  // S/W
  std::shared_ptr<uint8_t[]> pixels;
  FlutterDesktopPixelBuffer buffer = {};
};

class VideoOutput {
 public:
  int64_t texture_id() const { return shown_ ? shown_->id : 0; }

  VideoOutput(int64_t handle,
              VideoOutputConfiguration configuration,
              flutter::PluginRegistrarWindows* registrar,
              ThreadPool* thread_pool_ref);

  ~VideoOutput();

  void SetTextureUpdateCallback(
      std::function<void(int64_t, int64_t, int64_t)> callback);

  void SetSize(std::optional<int64_t> width, std::optional<int64_t> height);

  // Popcorn: how long frames took to draw since last asked, in microseconds
  // (the graphics chip's work too): how many, in all, and the longest.
  struct DrawTimes {
    int64_t frames = 0;
    int64_t total = 0;
    int64_t longest = 0;
  };
  DrawTimes TakeDrawTimes();

 private:
  void NotifyRender();

  void Render();

  void CheckAndResize();

  void Resize(int64_t required_width, int64_t required_height);

  // Flutter's done with |texture|: freed once its thread has let go of it.
  void Retire(std::shared_ptr<VideoOutputTexture>& texture);

  int64_t GetVideoWidth();

  int64_t GetVideoHeight();

  std::optional<int64_t> height_ = std::nullopt;
  std::optional<int64_t> width_ = std::nullopt;
  VideoOutputConfiguration configuration_ = VideoOutputConfiguration{};

  mpv_handle* handle_ = nullptr;
  mpv_render_context* render_context_ = nullptr;
  // The size drawn at, and the one before, which stays on screen until the
  // new one has a frame to show.
  std::shared_ptr<VideoOutputTexture> shown_;
  std::shared_ptr<VideoOutputTexture> before_;
  bool announce_ = false;
  int frames_since_resize_ = 0;
  std::mutex draw_times_mutex_ = std::mutex();
  DrawTimes draw_times_;
  flutter::PluginRegistrarWindows* registrar_ = nullptr;
  ThreadPool* thread_pool_ref_ = nullptr;
  // For preventing any asynchronous operations (primarily texture objects
  // deletion after unregister in |Resize|) access this object after
  // destruction.
  std::atomic<bool> destroyed_ = false;

  // H/W rendering.

  std::unique_ptr<ANGLESurfaceManager> surface_manager_ = nullptr;

  // S/W rendering.

  std::shared_ptr<uint8_t[]> pixel_buffer_ = nullptr;

  // Public notifier. This is called when a new texture is registered & texture
  // ID is changed. Only happens when video output resolution changes.
  std::function<void(int64_t, int64_t, int64_t)> texture_update_callback_ =
      [](int64_t, int64_t, int64_t) {};
};

#endif  // VIDEO_OUTPUT_H_
