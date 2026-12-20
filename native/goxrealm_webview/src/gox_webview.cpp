#include "gox_webview.h"

#include <algorithm>
#include <cstring>

namespace gox {

namespace {

constexpr int64_t kImageFormatRGBA8 = 5;
constexpr uint32_t kPropertyHintNone = 0;
constexpr uint32_t kPropertyHintResourceType = 17;
constexpr uint32_t kPropertyUsageDefault = 6;

const GDExtensionInstanceBindingCallbacks kInstanceBindingCallbacks = {
    nullptr, // create_callback
    nullptr, // free_callback
    nullptr, // reference_callback
};

struct PropertyDesc {
    GDExtensionVariantType type;
    const char *name;
    const char *class_name = "";
    uint32_t hint = kPropertyHintNone;
    const char *hint_string = "";
    uint32_t usage = kPropertyUsageDefault;
};

struct ScopedPropInfo {
    ScopedStringName name;
    ScopedStringName class_name;
    ScopedString hint_string;
    GDExtensionPropertyInfo info;

    explicit ScopedPropInfo(const PropertyDesc &d)
        : name(d.name), class_name(d.class_name), hint_string(d.hint_string) {
        info.type = d.type;
        info.name = name.ptr();
        info.class_name = class_name.ptr();
        info.hint = d.hint;
        info.hint_string = hint_string.ptr();
        info.usage = d.usage;
    }
};

void register_method(
    const ScopedStringName &cls_name,
    const char *method_name,
    GDExtensionClassMethodCall call_func,
    GDExtensionClassMethodPtrCall ptrcall_func,
    bool has_return,
    const PropertyDesc &ret_desc,
    const std::vector<PropertyDesc> &args_desc) {
    ScopedStringName sn_method(method_name);
    ScopedPropInfo ret_prop(ret_desc);

    std::vector<std::unique_ptr<ScopedPropInfo>> arg_holders;
    std::vector<GDExtensionPropertyInfo> arg_infos;
    std::vector<GDExtensionClassMethodArgumentMetadata> arg_meta;
    arg_holders.reserve(args_desc.size());
    arg_infos.reserve(args_desc.size());
    arg_meta.reserve(args_desc.size());

    for (const auto &ad : args_desc) {
        arg_holders.push_back(std::make_unique<ScopedPropInfo>(ad));
        arg_infos.push_back(arg_holders.back()->info);
        arg_meta.push_back(GDEXTENSION_METHOD_ARGUMENT_METADATA_NONE);
    }

    GDExtensionClassMethodInfo mi = {};
    mi.name = sn_method.ptr();
    mi.method_userdata = nullptr;
    mi.call_func = call_func;
    mi.ptrcall_func = ptrcall_func;
    mi.method_flags = GDEXTENSION_METHOD_FLAGS_DEFAULT;
    mi.has_return_value = has_return ? 1 : 0;
    mi.return_value_info = has_return ? &ret_prop.info : nullptr;
    mi.return_value_metadata = GDEXTENSION_METHOD_ARGUMENT_METADATA_NONE;
    mi.argument_count = static_cast<uint32_t>(arg_infos.size());
    mi.arguments_info = arg_infos.empty() ? nullptr : arg_infos.data();
    mi.arguments_metadata = arg_meta.empty() ? nullptr : arg_meta.data();
    mi.default_argument_count = 0;
    mi.default_arguments = nullptr;

    g_api.classdb_register_extension_class_method(g_api.library, cls_name.cptr(), &mi);
}

void register_signal(
    const ScopedStringName &cls_name,
    const char *signal_name,
    const std::vector<PropertyDesc> &args_desc) {
    ScopedStringName sn_sig(signal_name);
    std::vector<std::unique_ptr<ScopedPropInfo>> arg_holders;
    std::vector<GDExtensionPropertyInfo> arg_infos;
    arg_holders.reserve(args_desc.size());
    arg_infos.reserve(args_desc.size());

    for (const auto &ad : args_desc) {
        arg_holders.push_back(std::make_unique<ScopedPropInfo>(ad));
        arg_infos.push_back(arg_holders.back()->info);
    }

    g_api.classdb_register_extension_class_signal(
        g_api.library,
        cls_name.cptr(),
        sn_sig.cptr(),
        arg_infos.empty() ? nullptr : arg_infos.data(),
        static_cast<GDExtensionInt>(arg_infos.size()));
}

// ============================================================================
// GDExtension instance lifecycle callbacks
// ============================================================================

GDExtensionObjectPtr create_instance_cb(void *, GDExtensionBool) {
    ScopedStringName sn_parent("RefCounted");
    ScopedStringName sn_class("GoxWebView");
    GDExtensionObjectPtr obj = g_api.classdb_construct_object2(sn_parent.cptr());
    if (!obj) {
        return nullptr;
    }
    auto *inst = new GoxWebView(obj);
    g_api.object_set_instance(obj, sn_class.cptr(), inst);
    g_api.object_set_instance_binding(obj, g_api.library, inst, &kInstanceBindingCallbacks);
    return obj;
}

void free_instance_cb(void *, GDExtensionClassInstancePtr p_instance) {
    delete static_cast<GoxWebView *>(p_instance);
}

// ============================================================================
// Method thunks (call_func + ptrcall_func)
// ============================================================================

#define CHECK_ARGS(expected_count)                                             \
    do {                                                                       \
        if (p_argument_count < (expected_count)) {                             \
            if (r_error) {                                                     \
                r_error->error = GDEXTENSION_CALL_ERROR_TOO_FEW_ARGUMENTS;     \
                r_error->expected = (expected_count);                          \
            }                                                                  \
            g_api.variant_new_nil(r_return);                                   \
            return;                                                            \
        }                                                                      \
        if (r_error) {                                                         \
            r_error->error = GDEXTENSION_CALL_OK;                              \
        }                                                                      \
    } while (0)

// 1. initialize(width: int, height: int) -> bool
void call_initialize(void *, GDExtensionClassInstancePtr p_inst, const GDExtensionConstVariantPtr *p_args,
                     GDExtensionInt p_argument_count, GDExtensionVariantPtr r_return, GDExtensionCallError *r_error) {
    CHECK_ARGS(2);
    auto *self = static_cast<GoxWebView *>(p_inst);
    GDExtensionBool ok = self->initialize(static_cast<int>(gd_variant_to_int(p_args[0])),
                                          static_cast<int>(gd_variant_to_int(p_args[1])))
                             ? 1
                             : 0;
    g_api.variant_from_bool(r_return, &ok);
}

void ptrcall_initialize(void *, GDExtensionClassInstancePtr p_inst, const GDExtensionConstTypePtr *p_args,
                        GDExtensionTypePtr r_ret) {
    auto *self = static_cast<GoxWebView *>(p_inst);
    int64_t w = *static_cast<const int64_t *>(p_args[0]);
    int64_t h = *static_cast<const int64_t *>(p_args[1]);
    bool ok = self->initialize(static_cast<int>(w), static_cast<int>(h));
    if (r_ret) {
        *static_cast<uint8_t *>(r_ret) = ok ? 1 : 0;
    }
}

// 2. resize(width: int, height: int)
void call_resize(void *, GDExtensionClassInstancePtr p_inst, const GDExtensionConstVariantPtr *p_args,
                 GDExtensionInt p_argument_count, GDExtensionVariantPtr r_return, GDExtensionCallError *r_error) {
    CHECK_ARGS(2);
    auto *self = static_cast<GoxWebView *>(p_inst);
    self->resize(static_cast<int>(gd_variant_to_int(p_args[0])),
                 static_cast<int>(gd_variant_to_int(p_args[1])));
    g_api.variant_new_nil(r_return);
}

void ptrcall_resize(void *, GDExtensionClassInstancePtr p_inst, const GDExtensionConstTypePtr *p_args,
                    GDExtensionTypePtr) {
    auto *self = static_cast<GoxWebView *>(p_inst);
    int64_t w = *static_cast<const int64_t *>(p_args[0]);
    int64_t h = *static_cast<const int64_t *>(p_args[1]);
    self->resize(static_cast<int>(w), static_cast<int>(h));
}

// 3. load_url(url: String)
void call_load_url(void *, GDExtensionClassInstancePtr p_inst, const GDExtensionConstVariantPtr *p_args,
                   GDExtensionInt p_argument_count, GDExtensionVariantPtr r_return, GDExtensionCallError *r_error) {
    CHECK_ARGS(1);
    auto *self = static_cast<GoxWebView *>(p_inst);
    self->load_url(gd_variant_to_utf8(p_args[0]));
    g_api.variant_new_nil(r_return);
}

void ptrcall_load_url(void *, GDExtensionClassInstancePtr p_inst, const GDExtensionConstTypePtr *p_args,
                      GDExtensionTypePtr) {
    auto *self = static_cast<GoxWebView *>(p_inst);
    self->load_url(gd_string_to_utf8(p_args[0]));
}

// 4. go_back()
void call_go_back(void *, GDExtensionClassInstancePtr p_inst, const GDExtensionConstVariantPtr *,
                  GDExtensionInt, GDExtensionVariantPtr r_return, GDExtensionCallError *r_error) {
    if (r_error) r_error->error = GDEXTENSION_CALL_OK;
    static_cast<GoxWebView *>(p_inst)->go_back();
    g_api.variant_new_nil(r_return);
}

void ptrcall_go_back(void *, GDExtensionClassInstancePtr p_inst, const GDExtensionConstTypePtr *,
                     GDExtensionTypePtr) {
    static_cast<GoxWebView *>(p_inst)->go_back();
}

// 5. go_forward()
void call_go_forward(void *, GDExtensionClassInstancePtr p_inst, const GDExtensionConstVariantPtr *,
                     GDExtensionInt, GDExtensionVariantPtr r_return, GDExtensionCallError *r_error) {
    if (r_error) r_error->error = GDEXTENSION_CALL_OK;
    static_cast<GoxWebView *>(p_inst)->go_forward();
    g_api.variant_new_nil(r_return);
}

void ptrcall_go_forward(void *, GDExtensionClassInstancePtr p_inst, const GDExtensionConstTypePtr *,
                        GDExtensionTypePtr) {
    static_cast<GoxWebView *>(p_inst)->go_forward();
}

// 6. reload()
void call_reload(void *, GDExtensionClassInstancePtr p_inst, const GDExtensionConstVariantPtr *,
                 GDExtensionInt, GDExtensionVariantPtr r_return, GDExtensionCallError *r_error) {
    if (r_error) r_error->error = GDEXTENSION_CALL_OK;
    static_cast<GoxWebView *>(p_inst)->reload();
    g_api.variant_new_nil(r_return);
}

void ptrcall_reload(void *, GDExtensionClassInstancePtr p_inst, const GDExtensionConstTypePtr *,
                    GDExtensionTypePtr) {
    static_cast<GoxWebView *>(p_inst)->reload();
}

// 7. eval_js(script: String)
void call_eval_js(void *, GDExtensionClassInstancePtr p_inst, const GDExtensionConstVariantPtr *p_args,
                  GDExtensionInt p_argument_count, GDExtensionVariantPtr r_return, GDExtensionCallError *r_error) {
    CHECK_ARGS(1);
    auto *self = static_cast<GoxWebView *>(p_inst);
    self->eval_js(gd_variant_to_utf8(p_args[0]));
    g_api.variant_new_nil(r_return);
}

void ptrcall_eval_js(void *, GDExtensionClassInstancePtr p_inst, const GDExtensionConstTypePtr *p_args,
                     GDExtensionTypePtr) {
    auto *self = static_cast<GoxWebView *>(p_inst);
    self->eval_js(gd_string_to_utf8(p_args[0]));
}

// 8. inject_pointer(kind: int, x: float, y: float, button: int, wheel_y: float)
void call_inject_pointer(void *, GDExtensionClassInstancePtr p_inst, const GDExtensionConstVariantPtr *p_args,
                         GDExtensionInt p_argument_count, GDExtensionVariantPtr r_return, GDExtensionCallError *r_error) {
    CHECK_ARGS(5);
    auto *self = static_cast<GoxWebView *>(p_inst);
    self->inject_pointer(
        static_cast<int>(gd_variant_to_int(p_args[0])),
        static_cast<float>(gd_variant_to_double(p_args[1])),
        static_cast<float>(gd_variant_to_double(p_args[2])),
        static_cast<int>(gd_variant_to_int(p_args[3])),
        static_cast<float>(gd_variant_to_double(p_args[4])));
    g_api.variant_new_nil(r_return);
}

void ptrcall_inject_pointer(void *, GDExtensionClassInstancePtr p_inst, const GDExtensionConstTypePtr *p_args,
                            GDExtensionTypePtr) {
    auto *self = static_cast<GoxWebView *>(p_inst);
    int64_t kind = *static_cast<const int64_t *>(p_args[0]);
    double x = *static_cast<const double *>(p_args[1]);
    double y = *static_cast<const double *>(p_args[2]);
    int64_t button = *static_cast<const int64_t *>(p_args[3]);
    double wheel_y = *static_cast<const double *>(p_args[4]);
    self->inject_pointer(static_cast<int>(kind), static_cast<float>(x), static_cast<float>(y),
                         static_cast<int>(button), static_cast<float>(wheel_y));
}

#if defined(__APPLE__)
void call_inject_scroll(void *, GDExtensionClassInstancePtr p_inst, const GDExtensionConstVariantPtr *p_args,
                        GDExtensionInt p_argument_count, GDExtensionVariantPtr r_return, GDExtensionCallError *r_error) {
    CHECK_ARGS(4);
    static_cast<GoxWebView *>(p_inst)->inject_scroll(
        gd_variant_to_double(p_args[0]), gd_variant_to_double(p_args[1]),
        gd_variant_to_double(p_args[2]), gd_variant_to_double(p_args[3]));
    g_api.variant_new_nil(r_return);
}

void ptrcall_inject_scroll(void *, GDExtensionClassInstancePtr p_inst, const GDExtensionConstTypePtr *p_args,
                           GDExtensionTypePtr) {
    static_cast<GoxWebView *>(p_inst)->inject_scroll(
        *static_cast<const double *>(p_args[0]), *static_cast<const double *>(p_args[1]),
        *static_cast<const double *>(p_args[2]), *static_cast<const double *>(p_args[3]));
}
#endif

// 9. inject_key(keycode: int, unicode: int, pressed: bool)
void call_inject_key(void *, GDExtensionClassInstancePtr p_inst, const GDExtensionConstVariantPtr *p_args,
                     GDExtensionInt p_argument_count, GDExtensionVariantPtr r_return, GDExtensionCallError *r_error) {
    CHECK_ARGS(3);
    auto *self = static_cast<GoxWebView *>(p_inst);
    self->inject_key(gd_variant_to_int(p_args[0]),
                     gd_variant_to_int(p_args[1]),
                     gd_variant_to_bool(p_args[2]));
    g_api.variant_new_nil(r_return);
}

void ptrcall_inject_key(void *, GDExtensionClassInstancePtr p_inst, const GDExtensionConstTypePtr *p_args,
                        GDExtensionTypePtr) {
    auto *self = static_cast<GoxWebView *>(p_inst);
    int64_t keycode = *static_cast<const int64_t *>(p_args[0]);
    int64_t unicode = *static_cast<const int64_t *>(p_args[1]);
    bool pressed = (*static_cast<const uint8_t *>(p_args[2])) != 0;
    self->inject_key(keycode, unicode, pressed);
}

// 10. poll_frame() -> bool
void call_poll_frame(void *, GDExtensionClassInstancePtr p_inst, const GDExtensionConstVariantPtr *,
                     GDExtensionInt, GDExtensionVariantPtr r_return, GDExtensionCallError *r_error) {
    if (r_error) r_error->error = GDEXTENSION_CALL_OK;
    GDExtensionBool updated = static_cast<GoxWebView *>(p_inst)->poll_frame() ? 1 : 0;
    g_api.variant_from_bool(r_return, &updated);
}

void ptrcall_poll_frame(void *, GDExtensionClassInstancePtr p_inst, const GDExtensionConstTypePtr *,
                        GDExtensionTypePtr r_ret) {
    bool updated = static_cast<GoxWebView *>(p_inst)->poll_frame();
    if (r_ret) {
        *static_cast<uint8_t *>(r_ret) = updated ? 1 : 0;
    }
}

// 11. get_texture() -> ImageTexture
void call_get_texture(void *, GDExtensionClassInstancePtr p_inst, const GDExtensionConstVariantPtr *,
                      GDExtensionInt, GDExtensionVariantPtr r_return, GDExtensionCallError *r_error) {
    if (r_error) r_error->error = GDEXTENSION_CALL_OK;
    auto *self = static_cast<GoxWebView *>(p_inst);
    if (self->get_texture_object()) {
        g_api.variant_new_copy(r_return, self->get_texture_variant());
    } else {
        g_api.variant_new_nil(r_return);
    }
}

void ptrcall_get_texture(void *, GDExtensionClassInstancePtr p_inst, const GDExtensionConstTypePtr *,
                         GDExtensionTypePtr r_ret) {
    auto *self = static_cast<GoxWebView *>(p_inst);
    if (r_ret) {
        g_api.ref_set_object(r_ret, self->get_texture_object());
    }
}

// 12. dispose()
void call_dispose(void *, GDExtensionClassInstancePtr p_inst, const GDExtensionConstVariantPtr *,
                  GDExtensionInt, GDExtensionVariantPtr r_return, GDExtensionCallError *r_error) {
    if (r_error) r_error->error = GDEXTENSION_CALL_OK;
    static_cast<GoxWebView *>(p_inst)->dispose();
    g_api.variant_new_nil(r_return);
}

void ptrcall_dispose(void *, GDExtensionClassInstancePtr p_inst, const GDExtensionConstTypePtr *,
                     GDExtensionTypePtr) {
    static_cast<GoxWebView *>(p_inst)->dispose();
}

#undef CHECK_ARGS

} // namespace

// ============================================================================
// GoxWebView class implementation
// ============================================================================

GoxWebView::GoxWebView(GDExtensionObjectPtr owner) : owner_(owner) {}

GoxWebView::~GoxWebView() {
    dispose();
}

void GoxWebView::register_class() {
    ScopedStringName sn_class("GoxWebView");
    ScopedStringName sn_parent("RefCounted");

    GDExtensionClassCreationInfo4 info = {};
    info.is_virtual = 0;
    info.is_abstract = 0;
    info.is_exposed = 1;
    info.is_runtime = 0;
    info.create_instance_func = create_instance_cb;
    info.free_instance_func = free_instance_cb;

    g_api.classdb_register_extension_class4(g_api.library, sn_class.cptr(), sn_parent.cptr(), &info);

    const PropertyDesc kVoidRet = {GDEXTENSION_VARIANT_TYPE_NIL, ""};
    const PropertyDesc kBoolRet = {GDEXTENSION_VARIANT_TYPE_BOOL, ""};
    const PropertyDesc kTexRet = {
        GDEXTENSION_VARIANT_TYPE_OBJECT,
        "",
        "ImageTexture",
        kPropertyHintResourceType,
        "ImageTexture",
        kPropertyUsageDefault,
    };

    register_method(sn_class, "initialize", call_initialize, ptrcall_initialize, true, kBoolRet,
                    {{GDEXTENSION_VARIANT_TYPE_INT, "width"},
                     {GDEXTENSION_VARIANT_TYPE_INT, "height"}});

    register_method(sn_class, "resize", call_resize, ptrcall_resize, false, kVoidRet,
                    {{GDEXTENSION_VARIANT_TYPE_INT, "width"},
                     {GDEXTENSION_VARIANT_TYPE_INT, "height"}});

    register_method(sn_class, "load_url", call_load_url, ptrcall_load_url, false, kVoidRet,
                    {{GDEXTENSION_VARIANT_TYPE_STRING, "url"}});

    register_method(sn_class, "go_back", call_go_back, ptrcall_go_back, false, kVoidRet, {});
    register_method(sn_class, "go_forward", call_go_forward, ptrcall_go_forward, false, kVoidRet, {});
    register_method(sn_class, "reload", call_reload, ptrcall_reload, false, kVoidRet, {});

    register_method(sn_class, "eval_js", call_eval_js, ptrcall_eval_js, false, kVoidRet,
                    {{GDEXTENSION_VARIANT_TYPE_STRING, "script"}});

    register_method(sn_class, "inject_pointer", call_inject_pointer, ptrcall_inject_pointer, false, kVoidRet,
                    {{GDEXTENSION_VARIANT_TYPE_INT, "kind"},
                     {GDEXTENSION_VARIANT_TYPE_FLOAT, "x"},
                     {GDEXTENSION_VARIANT_TYPE_FLOAT, "y"},
                     {GDEXTENSION_VARIANT_TYPE_INT, "button"},
                     {GDEXTENSION_VARIANT_TYPE_FLOAT, "wheel_y"}});

#if defined(__APPLE__)
    register_method(sn_class, "inject_scroll", call_inject_scroll, ptrcall_inject_scroll, false, kVoidRet,
                    {{GDEXTENSION_VARIANT_TYPE_FLOAT, "x"},
                     {GDEXTENSION_VARIANT_TYPE_FLOAT, "y"},
                     {GDEXTENSION_VARIANT_TYPE_FLOAT, "dx"},
                     {GDEXTENSION_VARIANT_TYPE_FLOAT, "dy"}});
#endif

    register_method(sn_class, "inject_key", call_inject_key, ptrcall_inject_key, false, kVoidRet,
                    {{GDEXTENSION_VARIANT_TYPE_INT, "keycode"},
                     {GDEXTENSION_VARIANT_TYPE_INT, "unicode"},
                     {GDEXTENSION_VARIANT_TYPE_BOOL, "pressed"}});

    register_method(sn_class, "poll_frame", call_poll_frame, ptrcall_poll_frame, true, kBoolRet, {});
    register_method(sn_class, "get_texture", call_get_texture, ptrcall_get_texture, true, kTexRet, {});
    register_method(sn_class, "dispose", call_dispose, ptrcall_dispose, false, kVoidRet, {});

    // 4 contract signals
    register_signal(sn_class, "url_changed", {{GDEXTENSION_VARIANT_TYPE_STRING, "url"}});
    register_signal(sn_class, "title_changed", {{GDEXTENSION_VARIANT_TYPE_STRING, "title"}});
    register_signal(sn_class, "nav_state_changed",
                    {{GDEXTENSION_VARIANT_TYPE_BOOL, "can_back"},
                     {GDEXTENSION_VARIANT_TYPE_BOOL, "can_fwd"},
                     {GDEXTENSION_VARIANT_TYPE_BOOL, "loading"}});
    register_signal(sn_class, "web_message_received", {{GDEXTENSION_VARIANT_TYPE_STRING, "payload"}});
}

bool GoxWebView::initialize(int width, int height) {
    dispose();

    width_ = std::clamp(width, 64, 4096);
    height_ = std::clamp(height, 64, 4096);

    ensure_placeholder_texture(width_, height_);

    backend_ = create_platform_webview_backend();
    if (!backend_) {
        gd_log_error("GoxWebView: no native WebView backend compiled for this platform.");
        return false;
    }

    WebViewCallbacks cbs;
    cbs.on_url_changed = [this](const std::string &url) {
        PendingEvent ev;
        ev.type = PendingEvent::Type::UrlChanged;
        ev.text = url;
        enqueue_event(std::move(ev));
    };
    cbs.on_title_changed = [this](const std::string &title) {
        PendingEvent ev;
        ev.type = PendingEvent::Type::TitleChanged;
        ev.text = title;
        enqueue_event(std::move(ev));
    };
    cbs.on_nav_state_changed = [this](bool can_back, bool can_fwd, bool loading) {
        PendingEvent ev;
        ev.type = PendingEvent::Type::NavStateChanged;
        ev.can_back = can_back;
        ev.can_fwd = can_fwd;
        ev.loading = loading;
        enqueue_event(std::move(ev));
    };
    cbs.on_web_message = [this](const std::string &payload) {
        PendingEvent ev;
        ev.type = PendingEvent::Type::WebMessage;
        ev.text = payload;
        enqueue_event(std::move(ev));
    };

    initialized_ = backend_->initialize(width_, height_, cbs);
    if (!initialized_) {
        gd_log_error("GoxWebView: backend_->initialize() failed.");
        backend_.reset();
    }
    return initialized_;
}

void GoxWebView::resize(int width, int height) {
    width = std::clamp(width, 64, 4096);
    height = std::clamp(height, 64, 4096);
    if (width == width_ && height == height_) {
        return;
    }
    width_ = width;
    height_ = height;
    if (backend_ && initialized_) {
        backend_->resize(width_, height_);
    }
}

void GoxWebView::load_url(const std::string &url) {
    if (!backend_ || !initialized_ || url.empty()) {
        return;
    }
    if (!is_allowed_navigation_url(url)) {
        gd_log_warn("GoxWebView: blocked disallowed URL scheme: " + url);
        return;
    }
    backend_->load_url(url);
}

void GoxWebView::go_back() {
    if (backend_ && initialized_) {
        backend_->go_back();
    }
}

void GoxWebView::go_forward() {
    if (backend_ && initialized_) {
        backend_->go_forward();
    }
}

void GoxWebView::reload() {
    if (backend_ && initialized_) {
        backend_->reload();
    }
}

void GoxWebView::eval_js(const std::string &script) {
    if (backend_ && initialized_ && !script.empty()) {
        backend_->eval_js(script);
    }
}

void GoxWebView::inject_pointer(int kind, float x, float y, int button, float wheel_y) {
    if (!backend_ || !initialized_) {
        return;
    }
    backend_->inject_pointer(
        static_cast<PointerKind>(kind),
        x, y,
        static_cast<PointerButton>(button),
        wheel_y);
}

void GoxWebView::inject_key(int64_t keycode, int64_t unicode, bool pressed) {
    if (!backend_ || !initialized_) {
        return;
    }
    backend_->inject_key(keycode, unicode, pressed);
}

bool GoxWebView::poll_frame() {
    if (!backend_ || !initialized_) {
        return false;
    }

    bool updated = backend_->poll_frame(frame_scratch_);
    if (updated &&
        frame_scratch_.width > 0 &&
        frame_scratch_.height > 0 &&
        frame_scratch_.rgba.size() >= static_cast<size_t>(frame_scratch_.width) * static_cast<size_t>(frame_scratch_.height) * 4u) {
        upload_rgba_frame(frame_scratch_.rgba.data(), frame_scratch_.width, frame_scratch_.height);
    }

    drain_events();
    return updated;
}

void GoxWebView::dispose() {
    initialized_ = false;
    if (backend_) {
        backend_->dispose();
        backend_.reset();
    }
    frame_scratch_ = {};
    std::lock_guard<std::mutex> lock(events_mu_);
    pending_events_.clear();
}

void GoxWebView::enqueue_event(PendingEvent ev) {
    std::lock_guard<std::mutex> lock(events_mu_);
    pending_events_.push_back(std::move(ev));
}

void GoxWebView::drain_events() {
    std::vector<PendingEvent> batch;
    {
        std::lock_guard<std::mutex> lock(events_mu_);
        if (pending_events_.empty()) {
            return;
        }
        batch.swap(pending_events_);
    }

    for (const auto &ev : batch) {
        switch (ev.type) {
            case PendingEvent::Type::UrlChanged:
                emit_signal_1str("url_changed", ev.text);
                break;
            case PendingEvent::Type::TitleChanged:
                emit_signal_1str("title_changed", ev.text);
                break;
            case PendingEvent::Type::NavStateChanged:
                emit_signal_nav(ev.can_back, ev.can_fwd, ev.loading);
                break;
            case PendingEvent::Type::WebMessage:
                emit_signal_1str("web_message_received", ev.text);
                break;
        }
    }
}

void GoxWebView::ensure_placeholder_texture(int width, int height) {
    const size_t bytes = static_cast<size_t>(width) * static_cast<size_t>(height) * 4u;
    std::vector<uint8_t> placeholder(bytes);
    for (size_t i = 0; i < bytes; i += 4) {
        placeholder[i + 0] = 0x14;
        placeholder[i + 1] = 0x16;
        placeholder[i + 2] = 0x1B;
        placeholder[i + 3] = 0xFF;
    }
    upload_rgba_frame(placeholder.data(), width, height);
}

void GoxWebView::upload_rgba_frame(const uint8_t *rgba, int width, int height) {
    if (!rgba || width <= 0 || height <= 0 || !g_api.mb_image_create_from_data) {
        return;
    }

    const int64_t byte_len = static_cast<int64_t>(width) * static_cast<int64_t>(height) * 4;

    // Fresh PackedByteArray (refcount == 1) avoids an 8.3 MB Copy-on-Write duplicate of the
    // previous frame's buffer that Image::set_data still holds inside image_obj_.
    GdPackedByteArray pba = {};
    g_api.pba_ctor(&pba, nullptr);
    const GDExtensionConstTypePtr resize_args[1] = {&byte_len};
    int64_t resize_ret = 0;
    g_api.pba_resize(&pba, resize_args, &resize_ret, 1);

    uint8_t *dst = g_api.packed_byte_array_operator_index(&pba, 0);
    if (dst) {
        std::memcpy(dst, rgba, static_cast<size_t>(byte_len));
    }

    if (!image_obj_ || tex_w_ != width || tex_h_ != height) {
        ScopedVariant v_w;
        v_w.set_int(width);
        ScopedVariant v_h;
        v_h.set_int(height);
        ScopedVariant v_mips;
        v_mips.set_bool(false);
        ScopedVariant v_fmt;
        v_fmt.set_int(kImageFormatRGBA8);
        ScopedVariant v_data;
        v_data.set_packed_byte_array(&pba);
        g_api.pba_dtor(&pba);

        const GDExtensionConstVariantPtr img_args[5] = {
            v_w.cptr(), v_h.cptr(), v_mips.cptr(), v_fmt.cptr(), v_data.cptr()
        };
        GDExtensionCallError call_err = {};

        ScopedVariant new_img;
        g_api.object_method_bind_call(
            g_api.mb_image_create_from_data,
            nullptr,
            img_args,
            5,
            new_img.ptr(),
            &call_err);

        GDExtensionObjectPtr new_img_obj = new_img.as_object();
        if (!new_img_obj) {
            return;
        }
        image_var_.set_copy(new_img.cptr());
        image_obj_ = image_var_.as_object();
        tex_w_ = width;
        tex_h_ = height;

        if (!texture_obj_) {
            const GDExtensionConstVariantPtr tex_args[1] = {image_var_.cptr()};
            ScopedVariant new_tex;
            g_api.object_method_bind_call(
                g_api.mb_image_texture_create_from_image,
                nullptr,
                tex_args,
                1,
                new_tex.ptr(),
                &call_err);
            texture_var_.set_copy(new_tex.cptr());
            texture_obj_ = texture_var_.as_object();
        } else {
            const GDExtensionConstTypePtr ptr_tex_args[1] = {&image_obj_};
            g_api.object_method_bind_ptrcall(
                g_api.mb_image_texture_set_image,
                texture_obj_,
                ptr_tex_args,
                nullptr);
        }
    } else {
        // Fast per-frame path via direct ptrcall (zero Variant boxing overhead)
        const int64_t w64 = width;
        const int64_t h64 = height;
        const uint8_t mips_u8 = 0;
        const int64_t fmt64 = kImageFormatRGBA8;
        const GDExtensionConstTypePtr ptr_img_args[5] = {&w64, &h64, &mips_u8, &fmt64, &pba};

        g_api.object_method_bind_ptrcall(
            g_api.mb_image_set_data,
            image_obj_,
            ptr_img_args,
            nullptr);
        g_api.pba_dtor(&pba);

        if (texture_obj_) {
            const GDExtensionConstTypePtr ptr_tex_args[1] = {&image_obj_};
            g_api.object_method_bind_ptrcall(
                g_api.mb_image_texture_update,
                texture_obj_,
                ptr_tex_args,
                nullptr);
        }
    }
}

void GoxWebView::emit_signal_1str(const char *signal_name, const std::string &arg0) {
    if (!owner_ || !g_api.mb_object_emit_signal) {
        return;
    }
    ScopedVariant v_sig;
    v_sig.set_string_name(signal_name);
    ScopedVariant v_a0;
    v_a0.set_string(arg0);

    const GDExtensionConstVariantPtr args[2] = {v_sig.cptr(), v_a0.cptr()};
    ScopedVariant ret;
    GDExtensionCallError err = {};
    g_api.object_method_bind_call(g_api.mb_object_emit_signal, owner_, args, 2, ret.ptr(), &err);
}

void GoxWebView::emit_signal_nav(bool can_back, bool can_fwd, bool loading) {
    if (!owner_ || !g_api.mb_object_emit_signal) {
        return;
    }
    ScopedVariant v_sig;
    v_sig.set_string_name("nav_state_changed");
    ScopedVariant v_back;
    v_back.set_bool(can_back);
    ScopedVariant v_fwd;
    v_fwd.set_bool(can_fwd);
    ScopedVariant v_loading;
    v_loading.set_bool(loading);

    const GDExtensionConstVariantPtr args[4] = {v_sig.cptr(), v_back.cptr(), v_fwd.cptr(), v_loading.cptr()};
    ScopedVariant ret;
    GDExtensionCallError err = {};
    g_api.object_method_bind_call(g_api.mb_object_emit_signal, owner_, args, 4, ret.ptr(), &err);
}

} // namespace gox
