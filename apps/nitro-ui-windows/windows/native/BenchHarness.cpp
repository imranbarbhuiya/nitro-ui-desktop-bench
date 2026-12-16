// The benchmark harness of spec/SPEC.md and spec/WINDOWS.md for the NitroUI Windows app: the counterpart of
// apps/nitro-ui/macos/Sources/BenchNitroUI/main.swift. nitro-ui-windows compiles the C++ in windows/native/ into the
// executable; this file hooks the host (NitroWindows/AppHost.hpp) and drives every mode from the UI thread on
// CompositionTarget.Rendering, the frame clock requestAnimationFrame also ticks on.
#include <NitroUIRenderer/HybridListView.hpp>
#include <NitroUIRenderer/HybridWindow.hpp>
#include <NitroUIRenderer/WinView.hpp>
#include <NitroWindows/AppHost.hpp>

#include "NativeElement.hpp"

#include <winrt/Microsoft.UI.Xaml.Media.h>
#include <windows.h>

#include <algorithm>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <filesystem>
#include <fstream>
#include <functional>
#include <memory>
#include <string>
#include <vector>

namespace {

using margelo::nitro::renderer::HybridListView;
using margelo::nitro::renderer::HybridWindow;
using margelo::nitro::renderer::WinView;
using margelo::nitro::windows::AppHost;
namespace mux = winrt::Microsoft::UI::Xaml;

constexpr int kRowCount = 100'000;
constexpr size_t kMountCount = 2'000;
constexpr double kRowHeight = 64;

// Configuration (environment)

std::string env(const char* name) {
  char* value = nullptr;
  size_t length = 0;
  if (_dupenv_s(&value, &length, name) != 0 || value == nullptr) {
    return {};
  }
  std::string result(value);
  std::free(value);
  return result;
}

double envNumber(const char* name, double fallback) {
  const auto raw = env(name);
  if (raw.empty()) {
    return fallback;
  }
  char* end = nullptr;
  const double value = std::strtod(raw.c_str(), &end);
  return end != raw.c_str() && std::isfinite(value) ? value : fallback;
}

struct Config {
  std::string mode = env("BENCH_MODE").empty() ? "interactive" : env("BENCH_MODE");
  double warmupS = envNumber("BENCH_WARMUP_S", 10);
  double idleS = envNumber("BENCH_IDLE_S", 30);
  double scrollS = envNumber("BENCH_SCROLL_S", 10);
  double scrollSpeed = envNumber("BENCH_SCROLL_SPEED", 4000);
  double cooldownS = envNumber("BENCH_COOLDOWN_S", 10);
  double updateS = envNumber("BENCH_UPDATE_S", 5);
  int mountReps = std::max(1, static_cast<int>(envNumber("BENCH_MOUNT_REPS", 10)));
  int mountPauseMs = static_cast<int>(envNumber("BENCH_MOUNT_PAUSE_MS", 400));
  std::string screenshotPath = env("BENCH_SCREENSHOT_PATH").empty() ? "screenshot.png" : env("BENCH_SCREENSHOT_PATH");
  double burnMs = envNumber("BENCH_BURN_MS", 0);
  int holdMs = static_cast<int>(envNumber("BENCH_HOLD_MS", 300));
  std::string eventsFile = env("BENCH_EVENTS_FILE");
  std::string outFile = env("BENCH_OUT_FILE");
};

// Clock: QueryPerformanceCounter in nanoseconds (spec/WINDOWS.md).

uint64_t nowNs() {
  static const int64_t frequency = [] {
    LARGE_INTEGER f;
    QueryPerformanceFrequency(&f);
    return f.QuadPart;
  }();
  LARGE_INTEGER counter;
  QueryPerformanceCounter(&counter);
  const auto c = static_cast<uint64_t>(counter.QuadPart);
  const auto f = static_cast<uint64_t>(frequency);
  return c / f * 1'000'000'000ULL + c % f * 1'000'000'000ULL / f;
}

double nowMs() {
  return static_cast<double>(nowNs()) / 1e6;
}

// JSON

std::string quote(const std::string& text) {
  std::string out = "\"";
  for (const unsigned char c : text) {
    switch (c) {
    case '"': out += "\\\""; break;
    case '\\': out += "\\\\"; break;
    case '\n': out += "\\n"; break;
    case '\r': out += "\\r"; break;
    case '\t': out += "\\t"; break;
    default:
      if (c < 0x20) {
        char buffer[8];
        std::snprintf(buffer, sizeof(buffer), "\\u%04x", c);
        out += buffer;
      } else {
        out += static_cast<char>(c);
      }
    }
  }
  return out + "\"";
}

std::string number(double value) {
  char buffer[64];
  std::snprintf(buffer, sizeof(buffer), "%.17g", value);
  return buffer;
}

std::string array(const std::vector<double>& values) {
  std::string out = "[";
  for (size_t i = 0; i < values.size(); i++) {
    out += (i == 0 ? "" : ",") + number(values[i]);
  }
  return out + "]";
}

std::filesystem::path utf8Path(const std::string& path) {
  return std::filesystem::path(std::u8string(path.begin(), path.end()));
}

class Events {
public:
  explicit Events(const std::string& path) {
    if (path.empty()) {
      return;
    }
    const auto file = utf8Path(path);
    std::error_code ignored;
    std::filesystem::create_directories(file.parent_path(), ignored);
    _handle = CreateFileW(file.c_str(), FILE_APPEND_DATA, FILE_SHARE_READ | FILE_SHARE_WRITE, nullptr, OPEN_ALWAYS,
                          FILE_ATTRIBUTE_NORMAL, nullptr);
  }

  /** `fields` is the JSON members after "event", each starting with a comma. */
  void emit(const std::string& name, const std::string& fields = {}) {
    const std::string line = "{\"event\":" + quote(name) + fields + ",\"ts_ns\":" + std::to_string(nowNs()) + "}\n";
    std::fwrite(line.data(), 1, line.size(), stdout);
    std::fflush(stdout);
    if (_handle != INVALID_HANDLE_VALUE) {
      DWORD written = 0;
      WriteFile(_handle, line.data(), static_cast<DWORD>(line.size()), &written, nullptr);
      FlushFileBuffers(_handle);
    }
  }

  void close() {
    if (_handle != INVALID_HANDLE_VALUE) {
      CloseHandle(_handle);
      _handle = INVALID_HANDLE_VALUE;
    }
  }

private:
  HANDLE _handle = INVALID_HANDLE_VALUE;
};

void writeOutput(const std::string& path, const std::string& json) {
  if (path.empty()) {
    return;
  }
  const auto file = utf8Path(path);
  std::error_code ignored;
  std::filesystem::create_directories(file.parent_path(), ignored);
  std::ofstream(file, std::ios::binary) << json;
}

// The view tree

void visit(WinView& view, const std::function<void(WinView&)>& fn) {
  fn(view);
  for (const auto& child : view.children()) {
    visit(*child, fn);
  }
}

std::shared_ptr<HybridListView> findList() {
  std::shared_ptr<HybridListView> found;
  if (auto root = AppHost::rootView()) {
    visit(*root, [&](WinView& view) {
      if (!found) {
        found = std::dynamic_pointer_cast<HybridListView>(view.sharedView());
      }
    });
  }
  return found;
}

/** The hidden tick view (tappable, no text) or the Mount/Unmount view (tappable, with text). */
std::shared_ptr<WinView> findTappable(bool withText) {
  std::shared_ptr<WinView> found;
  if (auto root = AppHost::rootView()) {
    visit(*root, [&](WinView& view) {
      if (!found && view.isTappable() && view.accessibleText().empty() != withText) {
        found = view.sharedView();
      }
    });
  }
  return found;
}

/** The mounted overlay: the scroll view that is not the list, holding the 2,000 labels. */
std::shared_ptr<WinView> findOverlay() {
  std::shared_ptr<WinView> found;
  if (auto root = AppHost::rootView()) {
    visit(*root, [&](WinView& view) {
      if (!found && view.kind() == WinView::Kind::Scroll && dynamic_cast<HybridListView*>(&view) == nullptr) {
        found = view.sharedView();
      }
    });
  }
  return found;
}

std::string firstLabelText(WinView& view) {
  std::string text;
  visit(view, [&](WinView& candidate) {
    if (text.empty() && candidate.kind() == WinView::Kind::Label) {
      text = candidate.ownText();
    }
  });
  return text;
}

// The frame clock: callbacks run inside the next CompositionTarget.Rendering with a new RenderingTime. A Rendering
// handler makes the compositor produce a frame every vsync, so the handler is attached only while a callback waits
// (spec/WINDOWS.md), like the display link the macOS apps run only during a phase that waits on frames.

class FrameClock {
public:
  ~FrameClock() { stop(); }

  void stop() {
    if (_token.value != 0) {
      mux::Media::CompositionTarget::Rendering(_token);
      _token = {};
    }
  }

  void next(std::function<void()> callback) {
    _waiters.push_back(std::move(callback));
    if (_token.value == 0) {
      _token = mux::Media::CompositionTarget::Rendering(
          [this](auto&&, const winrt::Windows::Foundation::IInspectable& args) { tick(args); });
    }
  }

private:
  void tick(const winrt::Windows::Foundation::IInspectable& args) {
    if (const auto rendering = args.try_as<mux::Media::RenderingEventArgs>()) {
      const auto time = rendering.RenderingTime();
      if (_hasTime && time == _lastTime) {
        return;
      }
      _hasTime = true;
      _lastTime = time;
    }
    auto waiters = std::move(_waiters);
    _waiters.clear();
    for (auto& waiter : waiters) {
      waiter();
    }
    // The waiters above may have asked for the next frame already.
    if (_waiters.empty()) {
      stop();
    }
  }

  winrt::event_token _token{};
  bool _hasTime = false;
  winrt::Windows::Foundation::TimeSpan _lastTime{};
  std::vector<std::function<void()>> _waiters;
};

// The protocol

class Bench : public std::enable_shared_from_this<Bench> {
public:
  void start() {
    waitForRows();
  }

private:
  Config _config;
  Events _events{_config.eventsFile};
  FrameClock _clock;

  void after(double ms, std::function<void()> fn) {
    AppHost::after(std::max(0.0, ms), std::move(fn));
  }

  void nextFrame(std::function<void()> fn) {
    _clock.next(std::move(fn));
  }

  void finish() {
    _events.emit("done");
    _events.close();
    _clock.stop();
    AppHost::exit(0);
  }

  // First frame with rows: the list has all 100,000 items and cells in view, then two frame-clock ticks (the other
  // Windows apps' definition; see spec/WINDOWS.md).
  void waitForRows() {
    auto self = shared_from_this();
    nextFrame([self] {
      const auto list = findList();
      if (list == nullptr || list->metrics().items != kRowCount || list->metrics().active == 0) {
        self->waitForRows();
        return;
      }
      self->nextFrame([self] { self->nextFrame([self] { self->firstFrame(); }); });
    });
  }

  void firstFrame() {
    const auto list = findList();
    const auto metrics = list->metrics();
    std::string row0;
    if (auto cell = list->cellAt(0)) {
      row0 = firstLabelText(*cell);
    }
    _events.emit("first_frame", ",\"framework\":\"nitro-ui\",\"row_count\":" + std::to_string(metrics.items) +
                                    ",\"visible_rows\":" + std::to_string(metrics.active) + ",\"row0_title\":" + quote(row0));
    auto self = shared_from_this();
    const auto& mode = _config.mode;
    if (mode == "interactive") {
      // The window stays open and nothing waits on frames.
    } else if (mode == "startup") {
      after(_config.holdMs, [self] { self->finish(); });
    } else if (mode == "screenshot") {
      after(450, [self] { self->screenshot(); });
    } else if (mode == "scroll") {
      after(500, [self] { self->scroll([self] { self->finish(); }); });
    } else if (mode == "lifecycle") {
      after(_config.warmupS * 1000, [self] {
        self->_events.emit("mem_baseline_ready");
        self->after(300, [self] {
          self->_events.emit("idle_start");
          self->after(self->_config.idleS * 1000, [self] {
            self->_events.emit("idle_end");
            self->scroll([self] {
              self->after(self->_config.cooldownS * 1000, [self] {
                self->_events.emit("mem_cooldown_ready");
                self->after(400, [self] { self->finish(); });
              });
            });
          });
        });
      });
    } else if (mode == "update") {
      after(500, [self] { self->update(); });
    } else if (mode == "mount") {
      after(500, [self] { self->mountRep(0); });
    } else {
      finish();
    }
  }

  void screenshot() {
    auto self = shared_from_this();
    const auto path = utf8Path(_config.screenshotPath);
    std::error_code ignored;
    std::filesystem::create_directories(path.parent_path(), ignored);
    AppHost::saveScreenshot(path.wstring(), [self, path](bool succeeded) {
      if (succeeded) {
        // The PNG's IHDR has the size, big-endian, at bytes 16..23.
        unsigned char header[24] = {};
        std::ifstream(path, std::ios::binary).read(reinterpret_cast<char*>(header), sizeof(header));
        const auto be32 = [&](int at) {
          return (uint32_t(header[at]) << 24) | (uint32_t(header[at + 1]) << 16) | (uint32_t(header[at + 2]) << 8) | header[at + 3];
        };
        self->_events.emit("screenshot_saved", ",\"path\":" + quote(self->_config.screenshotPath) + ",\"width\":" +
                                                   std::to_string(be32(16)) + ",\"height\":" + std::to_string(be32(20)));
      }
      self->finish();
    });
  }

  // Scroll: each tick sets the list's offset to min(elapsed * speed, target), as code would (List scrollTo).

  struct ScrollState {
    std::shared_ptr<HybridListView> list;
    double target = 0;
    double viewport = 0;
    double start = 0;
    double previous = 0;
    double finalOffset = 0;
    int frames = 0;
    int blankFrames = 0;
    int blankSlots = 0;
    int64_t previousFirst = -1;
    int64_t previousLast = -1;
    std::vector<double> intervals;
    std::function<void()> done;
  };

  void scroll(std::function<void()> done) {
    auto state = std::make_shared<ScrollState>();
    state->list = findList();
    const auto metrics = state->list->metrics();
    state->viewport = metrics.viewportLength;
    const double maxScroll = std::max(0.0, kRowCount * kRowHeight - state->viewport);
    state->target = std::min(_config.scrollS * _config.scrollSpeed, maxScroll);
    state->done = std::move(done);
    _events.emit("scroll_start", ",\"target_distance\":" + number(state->target) + ",\"burn_ms\":" + number(_config.burnMs));
    scrollStep(state);
  }

  void scrollStep(const std::shared_ptr<ScrollState>& state) {
    auto self = shared_from_this();
    nextFrame([self, state] {
      const double now = nowMs();
      // Rows the previous step put in view that have no cell now count as blank.
      if (state->previousFirst >= 0) {
        int blanks = 0;
        for (int64_t i = state->previousFirst; i <= state->previousLast; i++) {
          if (state->list->cellAt(static_cast<size_t>(i)) == nullptr) {
            blanks++;
          }
        }
        if (blanks > 0) {
          state->blankFrames++;
          state->blankSlots += blanks;
        }
      }
      if (state->frames == 0) {
        state->start = now;
      } else {
        state->intervals.push_back(now - state->previous);
      }
      state->previous = now;
      state->frames++;
      const double elapsedS = (now - state->start) / 1000;
      const double offset = std::min(elapsedS * self->_config.scrollSpeed, state->target);
      state->finalOffset = offset;
      state->list->scrollTo(offset, false);
      state->previousFirst = static_cast<int64_t>(std::floor(offset / kRowHeight));
      state->previousLast = std::min<int64_t>(kRowCount - 1, static_cast<int64_t>(std::floor((offset + std::max(0.0, state->viewport - 1)) / kRowHeight)));
      if (self->_config.burnMs > 0) {
        const double until = nowMs() + self->_config.burnMs;
        while (nowMs() < until) {
        }
      }
      if (elapsedS < self->_config.scrollS) {
        self->scrollStep(state);
        return;
      }
      const double duration = nowMs() - state->start;
      const std::string common = ",\"frames\":" + std::to_string(state->frames) + ",\"final_offset\":" + number(state->finalOffset) +
                                 ",\"target_distance\":" + number(state->target) +
                                 ",\"blank_rows_supported\":true,\"blank_row_frames\":" + std::to_string(state->blankFrames) +
                                 ",\"total_blank_slots\":" + std::to_string(state->blankSlots) + ",\"duration_ms\":" + number(duration);
      self->_events.emit("scroll_end", common + ",\"occluded\":false");
      writeOutput(self->_config.outFile, "{\"mode\":" + quote(self->_config.mode) + ",\"framework\":\"nitro-ui\",\"burn_ms\":" +
                                             number(self->_config.burnMs) + ",\"scroll_intervals_ms\":" + array(state->intervals) + common + "}");
      state->done();
    });
  }

  // Update: each tick taps the hidden tick view, whose handler sets the counter's React state.

  struct UpdateState {
    std::shared_ptr<WinView> tick;
    double start = 0;
    double previous = 0;
    int updates = 0;
    std::vector<double> intervals;
  };

  void update() {
    auto state = std::make_shared<UpdateState>();
    state->tick = findTappable(false);
    _events.emit("update_start");
    updateStep(state);
  }

  void updateStep(const std::shared_ptr<UpdateState>& state) {
    auto self = shared_from_this();
    nextFrame([self, state] {
      const double now = nowMs();
      if (state->updates == 0) {
        state->start = now;
      } else {
        state->intervals.push_back(now - state->previous);
      }
      state->previous = now;
      state->tick->fireTap();
      state->updates++;
      if ((now - state->start) / 1000 < self->_config.updateS) {
        self->updateStep(state);
        return;
      }
      const double duration = nowMs() - state->start;
      self->_events.emit("update_end", ",\"updates\":" + std::to_string(state->updates) + ",\"duration_ms\":" + number(duration) +
                                           ",\"occluded\":false");
      writeOutput(self->_config.outFile, "{\"mode\":\"update\",\"framework\":\"nitro-ui\",\"updates\":" + std::to_string(state->updates) +
                                             ",\"duration_ms\":" + number(duration) + ",\"update_intervals_ms\":" + array(state->intervals) + "}");
      self->finish();
    });
  }

  // Mount: tap Mount/Unmount, wait until the overlay's 2,000 labels are laid out (or the overlay is gone), then the next
  // tick presents that frame.

  std::vector<double> _mountMs;
  std::vector<double> _unmountMs;

  static bool mountSettled(bool mounted) {
    const auto overlay = findOverlay();
    if (!mounted) {
      return overlay == nullptr;
    }
    if (overlay == nullptr || overlay->children().empty()) {
      return false;
    }
    const auto& content = overlay->children().front();
    if (content->children().size() != kMountCount) {
      return false;
    }
    const auto element = content->children().back()->native().element;
    return element != nullptr && element.ActualHeight() > 0;
  }

  void toggleAndMeasure(bool mounted, std::function<void(double)> done) {
    const double t0 = nowMs();
    findTappable(true)->fireTap();
    waitSettled(mounted, t0, std::move(done));
  }

  void waitSettled(bool mounted, double t0, std::function<void(double)> done) {
    auto self = shared_from_this();
    nextFrame([self, mounted, t0, done = std::move(done)]() mutable {
      if (!mountSettled(mounted)) {
        self->waitSettled(mounted, t0, std::move(done));
        return;
      }
      self->nextFrame([t0, done = std::move(done)] { done(nowMs() - t0); });
    });
  }

  void mountRep(int rep) {
    auto self = shared_from_this();
    if (rep == _config.mountReps) {
      writeOutput(_config.outFile, "{\"mode\":\"mount\",\"framework\":\"nitro-ui\",\"reps\":" + std::to_string(_config.mountReps) +
                                       ",\"mount_ms\":" + array(_mountMs) + ",\"unmount_ms\":" + array(_unmountMs) + "}");
      _events.emit("mount_done", ",\"reps\":" + std::to_string(_config.mountReps));
      finish();
      return;
    }
    toggleAndMeasure(true, [self, rep](double mountMs) {
      self->_mountMs.push_back(mountMs);
      self->after(self->_config.mountPauseMs, [self, rep] {
        self->toggleAndMeasure(false, [self, rep](double unmountMs) {
          self->_unmountMs.push_back(unmountMs);
          self->after(self->_config.mountPauseMs, [self, rep] { self->mountRep(rep + 1); });
        });
      });
    });
  }
};

const bool registered = [] {
  // The window: 1100 x 700 points of client area, titled like the other apps.
  AppHost::onStarted([] { HybridWindow::setDefaults(L"Desktop Bench (nitro-ui)", 1100, 700); });
  AppHost::onLaunched([] { std::make_shared<Bench>()->start(); });
  return true;
}();

} // namespace
