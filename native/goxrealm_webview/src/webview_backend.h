#pragma once

#include <cstdint>
#include <functional>
#include <memory>
#include <string>
#include <vector>

namespace gox {

// Pointer event kind constants matching GdExtWebViewAdapter.gd contract (#144).
enum class PointerKind : int {
    Move = 0,
    Down = 1,
    Up = 2,
    Wheel = 3,
};

// Pointer button constants matching GdExtWebViewAdapter.gd contract (#144).
enum class PointerButton : int {
    None = 0,
    Left = 1,
    Right = 2,
    Middle = 3,
};

struct WebViewCallbacks {
    std::function<void(const std::string &url)> on_url_changed;
    std::function<void(const std::string &title)> on_title_changed;
    std::function<void(bool can_back, bool can_fwd, bool loading)> on_nav_state_changed;
    std::function<void(const std::string &payload)> on_web_message;
};

struct FrameBuffer {
    int width = 0;
    int height = 0;
    std::vector<uint8_t> rgba; // tightly packed RGBA8 (width * height * 4)
};

class IWebViewBackend {
public:
    virtual ~IWebViewBackend() = default;

    virtual bool initialize(int width, int height, const WebViewCallbacks &callbacks) = 0;
    virtual void resize(int width, int height) = 0;
    virtual void load_url(const std::string &url) = 0;
    virtual void go_back() = 0;
    virtual void go_forward() = 0;
    virtual void reload() = 0;
    virtual void eval_js(const std::string &script) = 0;
    virtual void inject_pointer(PointerKind kind, float x, float y, PointerButton button, float wheel_y) = 0;
#if defined(__APPLE__)
    virtual void inject_scroll(double x, double y, double dx, double dy) = 0;
#endif
    virtual void inject_key(int64_t keycode, int64_t unicode, bool pressed) = 0;

    // Pumps platform events / captures latest dirty frame into `out_frame` (RGBA8).
    // Returns true if a new frame was written into `out_frame`.
    virtual bool poll_frame(FrameBuffer &out_frame) = 0;

    virtual void dispose() = 0;
};

std::unique_ptr<IWebViewBackend> create_platform_webview_backend();

// Shared URL scheme filter: only allows http://, https://, about:blank
inline bool is_allowed_navigation_url(const std::string &url) {
    auto starts_with_ci = [&](const char *prefix) -> bool {
        size_t i = 0;
        while (prefix[i] != '\0') {
            if (i >= url.size()) {
                return false;
            }
            char c = url[i];
            if (c >= 'A' && c <= 'Z') {
                c = static_cast<char>(c - 'A' + 'a');
            }
            if (c != prefix[i]) {
                return false;
            }
            ++i;
        }
        return true;
    };
    return starts_with_ci("https://") || starts_with_ci("http://") || starts_with_ci("about:blank");
}

} // namespace gox
