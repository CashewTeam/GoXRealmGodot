#pragma once

#include <cstdint>
#include <memory>
#include <mutex>
#include <string>
#include <vector>

#include "gdext_api.h"
#include "webview_backend.h"

namespace gox {

class GoxWebView {
public:
    explicit GoxWebView(GDExtensionObjectPtr owner);
    ~GoxWebView();

    static void register_class();

    bool initialize(int width, int height);
    void resize(int width, int height);
    void load_url(const std::string &url);
    void go_back();
    void go_forward();
    void reload();
    void eval_js(const std::string &script);
    void inject_pointer(int kind, float x, float y, int button, float wheel_y);
#if defined(__APPLE__)
    void inject_scroll(double x, double y, double dx, double dy) {
        if (initialized_ && backend_) {
            backend_->inject_scroll(x, y, dx, dy);
        }
    }
#endif
    void inject_key(int64_t keycode, int64_t unicode, bool pressed);
    bool poll_frame();
    GDExtensionObjectPtr get_texture_object() const { return texture_obj_; }
    GDExtensionConstVariantPtr get_texture_variant() const { return texture_var_.cptr(); }
    void dispose();

private:
    struct PendingEvent {
        enum class Type { UrlChanged, TitleChanged, NavStateChanged, WebMessage };
        Type type;
        std::string text;
        bool can_back = false;
        bool can_fwd = false;
        bool loading = false;
    };

    void enqueue_event(PendingEvent ev);
    void drain_events();
    void upload_rgba_frame(const uint8_t *rgba, int width, int height);
    void ensure_placeholder_texture(int width, int height);
    void emit_signal_1str(const char *signal_name, const std::string &arg0);
    void emit_signal_nav(bool can_back, bool can_fwd, bool loading);

    GDExtensionObjectPtr owner_ = nullptr;
    std::unique_ptr<IWebViewBackend> backend_;

    int width_ = 1280;
    int height_ = 720;
    bool initialized_ = false;

    // Godot Image + ImageTexture held via Variants for rock-solid RefCounted lifetime
    ScopedVariant image_var_;
    ScopedVariant texture_var_;
    GDExtensionObjectPtr image_obj_ = nullptr;
    GDExtensionObjectPtr texture_obj_ = nullptr;
    int tex_w_ = 0;
    int tex_h_ = 0;

    FrameBuffer frame_scratch_;

    std::mutex events_mu_;
    std::vector<PendingEvent> pending_events_;
};

} // namespace gox
