#if defined(__APPLE__)

#import <AppKit/AppKit.h>
#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>
#import <WebKit/WebKit.h>

#include <algorithm>
#include <atomic>
#include <chrono>
#include <cmath>
#include <cstdint>
#include <memory>
#include <mutex>
#include <string>

#include "../gdext_api.h"
#include "../webview_backend.h"

namespace gox {
class MacOSWKWebViewBackend;
}

static const char *kMacDesktopUserAgent =
    "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 "
    "(KHTML, like Gecko) Version/17.6 Safari/605.1.15";

@interface GoxWKDelegate : NSObject <WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler>
@property (nonatomic, assign) gox::MacOSWKWebViewBackend *owner;
@end

// Godot owns keyboard focus and forwards keys to the page explicitly.
@interface GoxWKView : WKWebView
@end
@implementation GoxWKView
- (BOOL)acceptsFirstResponder { return NO; }
- (BOOL)becomeFirstResponder {
    // WebKit can request focus directly after a click. AppKit falls back
    // to the window when refused, so return keys to Godot after that change.
    NSWindow *host = self.window;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (host.firstResponder == host) [host makeFirstResponder:host.contentView];
    });
    return NO;
}
@end

namespace gox {

namespace {

NSWindow *godot_main_window() {
    // Godot 4.8 DisplayServer.window_get_native_handle(WINDOW_HANDLE, MAIN_WINDOW_ID).
    auto singleton = reinterpret_cast<GDExtensionInterfaceGlobalGetSingleton>(g_api.get_proc("global_get_singleton"));
    ScopedStringName display("DisplayServer");
    ScopedStringName get_handle("window_get_native_handle");
    auto method = g_api.classdb_get_method_bind(display.cptr(), get_handle.cptr(), 1096425680);
    auto server = singleton(display.cptr());
    if (!server || !method) return nil;
    const int64_t window_handle = 1, main_window_id = 0;
    const GDExtensionConstTypePtr args[] = {&window_handle, &main_window_id};
    int64_t handle = 0;
    g_api.object_method_bind_ptrcall(method, server, args, &handle);
    return (__bridge NSWindow *)reinterpret_cast<void *>(handle);
}

inline std::string nsstring_to_utf8(NSString *str) {
    if (!str) return {};
    const char *cstr = [str UTF8String];
    return cstr ? std::string(cstr) : std::string();
}

inline NSString *utf8_to_nsstring(const std::string &s) {
    return [[NSString alloc] initWithBytes:s.data()
                                    length:s.size()
                                  encoding:NSUTF8StringEncoding];
}

// Map common Godot 4 @GlobalScope.Key values to macOS virtual keyCodes (Carbon kVK_*).
unsigned short godot_key_to_macos_vk(int64_t keycode) {
    switch (keycode) {
        case 4194305: return 53;  // Escape
        case 4194306: return 48;  // Tab
        case 4194308: return 51;  // Backspace / Delete
        case 4194309: return 36;  // Return
        case 4194310: return 76;  // Keypad Enter
        case 4194312: return 117; // Forward Delete
        case 4194317: return 115; // Home
        case 4194318: return 119; // End
        case 4194319: return 123; // Left
        case 4194320: return 126; // Up
        case 4194321: return 124; // Right
        case 4194322: return 125; // Down
        case 4194323: return 116; // PageUp
        case 4194324: return 121; // PageDown
        case 32:      return 49;  // Space
        default:      return 0;
    }
}

void run_on_main_sync_or_now(void (^block)(void)) {
    if ([NSThread isMainThread]) {
        block();
    } else {
        dispatch_sync(dispatch_get_main_queue(), block);
    }
}

void run_on_main_async_or_now(void (^block)(void)) {
    if ([NSThread isMainThread]) {
        block();
    } else {
        dispatch_async(dispatch_get_main_queue(), block);
    }
}

} // namespace

class MacOSWKWebViewBackend final : public IWebViewBackend {
public:
    MacOSWKWebViewBackend() = default;
    ~MacOSWKWebViewBackend() override { dispose(); }

    bool initialize(int width, int height, const WebViewCallbacks &callbacks) override {
        dispose();

        width_ = std::clamp(width, 64, 4096);
        height_ = std::clamp(height, 64, 4096);
        callbacks_ = callbacks;
        disposed_.store(false);
        snapshot_in_flight_.store(false);

        window_ = godot_main_window();
        if (!window_) return false;
        run_on_main_sync_or_now(^{
            @autoreleasepool {
                delegate_ = [[GoxWKDelegate alloc] init];
                delegate_.owner = this;

                WKWebViewConfiguration *config = [[WKWebViewConfiguration alloc] init];
                WKUserContentController *ucc = [[WKUserContentController alloc] init];
                [ucc addScriptMessageHandler:delegate_ name:@"goxrealm"];
                config.userContentController = ucc;

                if (@available(macOS 10.12, *)) {
                    config.mediaTypesRequiringUserActionForPlayback = WKAudiovisualMediaTypeNone;
                }
                config.preferences.javaScriptCanOpenWindowsAutomatically = NO;

                // A separate offscreen NSWindow makes WebKit throttle the page
                // as hidden. Render outside the game window's content bounds.
                NSRect content_rect = NSMakeRect(-width_, -height_, width_, height_);
                webview_ = [[GoxWKView alloc] initWithFrame:content_rect configuration:config];
                webview_.navigationDelegate = delegate_;
                webview_.UIDelegate = delegate_;
                webview_.customUserAgent = [NSString stringWithUTF8String:kMacDesktopUserAgent];

                // Observe KVO properties for SPA navigation (e.g. Bilibili pushState)
                [webview_ addObserver:delegate_ forKeyPath:@"URL" options:NSKeyValueObservingOptionNew context:nullptr];
                [webview_ addObserver:delegate_ forKeyPath:@"title" options:NSKeyValueObservingOptionNew context:nullptr];
                [webview_ addObserver:delegate_ forKeyPath:@"canGoBack" options:NSKeyValueObservingOptionNew context:nullptr];
                [webview_ addObserver:delegate_ forKeyPath:@"canGoForward" options:NSKeyValueObservingOptionNew context:nullptr];

                [window_.contentView addSubview:webview_];
            }
        });

        return webview_.window != nil;
    }

    void resize(int width, int height) override {
        width = std::clamp(width, 64, 4096);
        height = std::clamp(height, 64, 4096);
        width_ = width;
        height_ = height;

        run_on_main_async_or_now(^{
            if (disposed_.load() || !window_ || !webview_) return;
            [webview_ setFrame:NSMakeRect(-width, -height, width, height)];
            std::lock_guard<std::mutex> lock(frame_mu_);
            frame_dirty_ = false;
        });
    }

    void load_url(const std::string &url) override {
        if (!is_allowed_navigation_url(url)) return;
        std::string copy = url;
        run_on_main_async_or_now(^{
            if (disposed_.load() || !webview_) return;
            NSURL *nsurl = [NSURL URLWithString:utf8_to_nsstring(copy)];
            if (nsurl) {
                NSURLRequest *req = [NSURLRequest requestWithURL:nsurl];
                [webview_ loadRequest:req];
            }
        });
    }

    void go_back() override {
        run_on_main_async_or_now(^{
            if (!disposed_.load() && webview_ && [webview_ canGoBack]) {
                [webview_ goBack];
            }
        });
    }

    void go_forward() override {
        run_on_main_async_or_now(^{
            if (!disposed_.load() && webview_ && [webview_ canGoForward]) {
                [webview_ goForward];
            }
        });
    }

    void reload() override {
        run_on_main_async_or_now(^{
            if (!disposed_.load() && webview_) {
                [webview_ reload];
            }
        });
    }

    void eval_js(const std::string &script) override {
        std::string copy = script;
        run_on_main_async_or_now(^{
            if (disposed_.load() || !webview_) return;
            [webview_ evaluateJavaScript:utf8_to_nsstring(copy) completionHandler:nil];
        });
    }

    void inject_scroll(double x, double y, double dx, double dy) override {
        run_on_main_async_or_now(^{
            if (disposed_.load() || !webview_ || !window_) return;
            // Godot already includes macOS momentum. Preserve fractional motion
            // across events and convert pan direction back to Quartz deltas.
            scroll_remainder_.x -= dx;
            scroll_remainder_.y -= dy;
            const int32_t horizontal = static_cast<int32_t>(scroll_remainder_.x);
            const int32_t vertical = static_cast<int32_t>(scroll_remainder_.y);
            if (!horizontal && !vertical) return;
            scroll_remainder_.x -= horizontal;
            scroll_remainder_.y -= vertical;
            send_scroll(window_point(x, y), kCGScrollEventUnitPixel, vertical, horizontal);
        });
    }

    void inject_pointer(PointerKind kind, float x, float y, PointerButton button, float wheel_y) override {
        run_on_main_async_or_now(^{
            if (disposed_.load() || !webview_ || !window_) return;
            const CGFloat wx = std::clamp<CGFloat>(x, 0.0, static_cast<CGFloat>(width_));
            const CGFloat wy = std::clamp<CGFloat>(y, 0.0, static_cast<CGFloat>(height_));
            NSPoint loc = window_point(wx, wy);
            NSTimeInterval ts = [[NSProcessInfo processInfo] systemUptime];
            if (kind == PointerKind::Wheel) {
                send_scroll(loc, kCGScrollEventUnitLine, std::lround(wheel_y * 3.0f), 0);
                return;
            }

            NSView *target = hit_view(loc);
            NSEventType ev_type = NSEventTypeMouseMoved;
            NSInteger btn_num = 0;
            if (kind == PointerKind::Move) {
                ev_type = left_down_ ? NSEventTypeLeftMouseDragged : NSEventTypeMouseMoved;
            } else if (kind == PointerKind::Down) {
                if (button == PointerButton::Right) {
                    ev_type = NSEventTypeRightMouseDown;
                    btn_num = 1;
                } else if (button == PointerButton::Middle) {
                    ev_type = NSEventTypeOtherMouseDown;
                    btn_num = 2;
                } else {
                    ev_type = NSEventTypeLeftMouseDown;
                    left_down_ = true;
                }
            } else if (kind == PointerKind::Up) {
                if (button == PointerButton::Right) {
                    ev_type = NSEventTypeRightMouseUp;
                    btn_num = 1;
                } else if (button == PointerButton::Middle) {
                    ev_type = NSEventTypeOtherMouseUp;
                    btn_num = 2;
                } else {
                    ev_type = NSEventTypeLeftMouseUp;
                    left_down_ = false;
                }
            }

            NSEvent *ev = [NSEvent mouseEventWithType:ev_type
                                             location:loc
                                        modifierFlags:0
                                            timestamp:ts
                                         windowNumber:window_.windowNumber
                                              context:nil
                                          eventNumber:++event_seq_
                                           clickCount:(kind == PointerKind::Move ? 0 : 1)
                                             pressure:(kind == PointerKind::Down ? 1.0f : 0.0f)];
            (void)btn_num;
            if (!ev) return;

            switch (ev_type) {
                case NSEventTypeMouseMoved:       [target mouseMoved:ev]; break;
                case NSEventTypeLeftMouseDragged: [target mouseDragged:ev]; break;
                case NSEventTypeLeftMouseDown:    [target mouseDown:ev]; break;
                case NSEventTypeLeftMouseUp:      [target mouseUp:ev]; break;
                case NSEventTypeRightMouseDown:   [target rightMouseDown:ev]; break;
                case NSEventTypeRightMouseUp:     [target rightMouseUp:ev]; break;
                case NSEventTypeOtherMouseDown:   [target otherMouseDown:ev]; break;
                case NSEventTypeOtherMouseUp:     [target otherMouseUp:ev]; break;
                default: break;
            }
        });
    }

    void inject_key(int64_t keycode, int64_t unicode, bool pressed) override {
        run_on_main_async_or_now(^{
            if (disposed_.load() || !webview_ || !window_) return;

            NSString *chars = @"";
            if (unicode >= 32 && unicode <= 0x10FFFF) {
                uint32_t cp = static_cast<uint32_t>(unicode);
                chars = [[NSString alloc] initWithBytes:&cp
                                                 length:sizeof(cp)
                                               encoding:NSUTF32LittleEndianStringEncoding];
            } else if (keycode == 4194309 || keycode == 4194310) {
                chars = @"\r";
            } else if (keycode == 4194308) {
                chars = @"\x7f";
            } else if (keycode == 4194306) {
                chars = @"\t";
            }

            unsigned short vk = godot_key_to_macos_vk(keycode);
            NSEvent *ev = [NSEvent keyEventWithType:(pressed ? NSEventTypeKeyDown : NSEventTypeKeyUp)
                                           location:NSZeroPoint
                                      modifierFlags:0
                                          timestamp:[[NSProcessInfo processInfo] systemUptime]
                                       windowNumber:window_.windowNumber
                                            context:nil
                                         characters:chars
                        charactersIgnoringModifiers:chars
                                          isARepeat:NO
                                            keyCode:vk];
            if (!ev) return;
            if (pressed) {
                [webview_ keyDown:ev];
            } else {
                [webview_ keyUp:ev];
            }
        });
    }

    bool poll_frame(FrameBuffer &out_frame) override {
        if (disposed_.load()) return false;

        // During scrolling keep one snapshot in flight. Outside interaction,
        // retain the normal 30 Hz budget for video and page updates.
        auto now = std::chrono::steady_clock::now();
        if (!snapshot_in_flight_.load() && (now < scrolling_until_ ||
            now - last_snapshot_req_ >= std::chrono::milliseconds(32))) {
            last_snapshot_req_ = now;
            request_snapshot();
        }

        std::lock_guard<std::mutex> lock(frame_mu_);
        if (!frame_dirty_ || latest_frame_.width <= 0 || latest_frame_.height <= 0) {
            return false;
        }
        frame_dirty_ = false;
        // The caller keeps the last uploaded pixels. Swap buffers only when
        // they change, avoiding an extra full-frame copy for dirty detection.
        if (out_frame.width == latest_frame_.width && out_frame.height == latest_frame_.height &&
            out_frame.rgba == latest_frame_.rgba) {
            return false;
        }
        out_frame.width = latest_frame_.width;
        out_frame.height = latest_frame_.height;
        out_frame.rgba.swap(latest_frame_.rgba);
        return true;
    }

    void dispose() override {
        if (disposed_.exchange(true)) {
            return;
        }
        run_on_main_sync_or_now(^{
            @autoreleasepool {
                delegate_.owner = nullptr;
                if (webview_) {
                    @try {
                        [webview_ removeObserver:delegate_ forKeyPath:@"URL"];
                        [webview_ removeObserver:delegate_ forKeyPath:@"title"];
                        [webview_ removeObserver:delegate_ forKeyPath:@"canGoBack"];
                        [webview_ removeObserver:delegate_ forKeyPath:@"canGoForward"];
                    } @catch (...) {}
                    [webview_.configuration.userContentController removeScriptMessageHandlerForName:@"goxrealm"];
                    webview_.navigationDelegate = nil;
                    webview_.UIDelegate = nil;
                    [webview_ stopLoading];
                    [webview_ removeFromSuperview];
                    webview_ = nil;
                }
                window_ = nil;
                delegate_ = nil;
            }
        });
    }

    // Delegate callbacks
    void handle_url_changed(const std::string &url) {
        if (!disposed_.load() && callbacks_.on_url_changed) {
            callbacks_.on_url_changed(url);
        }
    }

    void handle_title_changed(const std::string &title) {
        if (!disposed_.load() && callbacks_.on_title_changed) {
            callbacks_.on_title_changed(title);
        }
    }

    void handle_nav_state(bool loading) {
        loading_ = loading;
        emit_current_nav_state();
    }

    void emit_current_nav_state() {
        if (disposed_.load() || !webview_ || !callbacks_.on_nav_state_changed) return;
        callbacks_.on_nav_state_changed([webview_ canGoBack] == YES,
                                        [webview_ canGoForward] == YES,
                                        loading_);
    }

    void handle_web_message(id body) {
        if (disposed_.load() || !callbacks_.on_web_message || !body) return;
        if ([body isKindOfClass:[NSString class]]) {
            callbacks_.on_web_message(nsstring_to_utf8((NSString *)body));
            return;
        }
        if ([NSJSONSerialization isValidJSONObject:body]) {
            NSError *err = nil;
            NSData *data = [NSJSONSerialization dataWithJSONObject:body options:0 error:&err];
            if (data && !err) {
                NSString *json = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
                callbacks_.on_web_message(nsstring_to_utf8(json));
            }
        }
    }

private:
    NSPoint window_point(CGFloat x, CGFloat y) const {
        return [webview_ convertPoint:NSMakePoint(x, webview_.flipped ? y : height_ - y) toView:nil];
    }

    NSView *hit_view(NSPoint loc) const {
        return [webview_ hitTest:[webview_.superview convertPoint:loc fromView:nil]] ?: webview_;
    }

    void send_scroll(NSPoint loc, CGScrollEventUnit unit, int32_t vertical, int32_t horizontal) {
        scrolling_until_ = std::chrono::steady_clock::now() + std::chrono::milliseconds(200);
        CGEventRef cg = CGEventCreateScrollWheelEvent(nullptr, unit, 2, vertical, horizontal);
        if (!cg) return;
        // eventWithCGEvent has no window. Undo AppKit's screen Y flip
        // so locationInWindow is local to the offscreen WebView.
        CGEventSetLocation(cg, CGPointMake(loc.x, NSMaxY(NSScreen.screens.firstObject.frame) - loc.y));
        NSEvent *ev = [NSEvent eventWithCGEvent:cg];
        CFRelease(cg);
        NSView *target = hit_view(loc);
        if (ev) [target scrollWheel:ev];
    }

    void request_snapshot() {
        if (snapshot_in_flight_.exchange(true)) return;

        const int target_w = width_;
        const int target_h = height_;

        run_on_main_async_or_now(^{
            if (disposed_.load() || !webview_.window) {
                snapshot_in_flight_.store(false);
                return;
            }

            WKSnapshotConfiguration *cfg = [[WKSnapshotConfiguration alloc] init];
            cfg.rect = CGRectMake(0, 0, target_w, target_h);
            // WKSnapshotConfiguration uses points, while the texture uses pixels.
            cfg.snapshotWidth = @(target_w / window_.backingScaleFactor);
            if (@available(macOS 10.15, *)) {
                cfg.afterScreenUpdates = NO;
            }

            // WebKit may finish after close_browser() has destroyed the backend.
            GoxWKDelegate *session = delegate_;
            [webview_ takeSnapshotWithConfiguration:cfg
                                  completionHandler:^(NSImage *snapshotImage, NSError *error) {
                auto *owner = session.owner;
                if (!owner) return;
                if (snapshotImage && !error && owner->width_ == target_w && owner->height_ == target_h) {
                    owner->rasterize_nsimage_rgba(snapshotImage, target_w, target_h);
                }
                owner->snapshot_in_flight_.store(false);
            }];
        });
    }

    void rasterize_nsimage_rgba(NSImage *img, int w, int h) {
        if (!img || w <= 0 || h <= 0) return;

        NSRect rect = NSMakeRect(0, 0, w, h);
        CGImageRef cg = [img CGImageForProposedRect:&rect context:nil hints:nil];
        if (!cg) return;

        std::lock_guard<std::mutex> lock(frame_mu_);
        auto &rgba = latest_frame_.rgba;
        rgba.resize(static_cast<size_t>(w) * static_cast<size_t>(h) * 4u);
        CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
        CGContextRef ctx = CGBitmapContextCreate(
            rgba.data(),
            static_cast<size_t>(w),
            static_cast<size_t>(h),
            8,
            static_cast<size_t>(w) * 4u,
            cs,
            kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
        CGColorSpaceRelease(cs);

        if (ctx) {
            CGContextSetBlendMode(ctx, kCGBlendModeCopy);
            CGContextDrawImage(ctx, CGRectMake(0, 0, w, h), cg);
            CGContextRelease(ctx);
            latest_frame_.width = w;
            latest_frame_.height = h;
            frame_dirty_ = true;
        }
    }

    int width_ = 1280;
    int height_ = 720;
    WebViewCallbacks callbacks_;

    __weak NSWindow *window_ = nil;
    WKWebView *webview_ = nil;
    GoxWKDelegate *delegate_ = nil;

    std::atomic<bool> disposed_{false};
    std::atomic<bool> snapshot_in_flight_{false};
    std::chrono::steady_clock::time_point last_snapshot_req_{};
    std::chrono::steady_clock::time_point scrolling_until_{};

    bool loading_ = false;
    bool left_down_ = false;
    NSPoint scroll_remainder_ = NSZeroPoint;
    NSInteger event_seq_ = 1;

    std::mutex frame_mu_;
    FrameBuffer latest_frame_;
    bool frame_dirty_ = false;
};

std::unique_ptr<IWebViewBackend> create_platform_webview_backend() {
    return std::make_unique<MacOSWKWebViewBackend>();
}

} // namespace gox

@implementation GoxWKDelegate

- (void)userContentController:(WKUserContentController *)userContentController
      didReceiveScriptMessage:(WKScriptMessage *)message {
    (void)userContentController;
    if (self.owner && [message.name isEqualToString:@"goxrealm"]) {
        self.owner->handle_web_message(message.body);
    }
}

- (void)webView:(WKWebView *)webView
    decidePolicyForNavigationAction:(WKNavigationAction *)navigationAction
                    decisionHandler:(void (^)(WKNavigationActionPolicy))decisionHandler {
    (void)webView;
    NSString *abs = navigationAction.request.URL.absoluteString;
    std::string url = abs ? std::string([abs UTF8String]) : std::string();
    if (gox::is_allowed_navigation_url(url)) {
        decisionHandler(WKNavigationActionPolicyAllow);
    } else {
        decisionHandler(WKNavigationActionPolicyCancel);
    }
}

- (void)webView:(WKWebView *)webView didStartProvisionalNavigation:(WKNavigation *)navigation {
    (void)webView;
    (void)navigation;
    if (self.owner) {
        self.owner->handle_nav_state(true);
    }
}

- (void)webView:(WKWebView *)webView didFinishNavigation:(WKNavigation *)navigation {
    (void)navigation;
    if (self.owner) {
        if (webView.URL.absoluteString) {
            self.owner->handle_url_changed([webView.URL.absoluteString UTF8String]);
        }
        self.owner->handle_nav_state(false);
    }
}

- (void)webView:(WKWebView *)webView didFailNavigation:(WKNavigation *)navigation withError:(NSError *)error {
    (void)webView;
    (void)navigation;
    (void)error;
    if (self.owner) {
        self.owner->handle_nav_state(false);
    }
}

- (void)webView:(WKWebView *)webView didFailProvisionalNavigation:(WKNavigation *)navigation withError:(NSError *)error {
    (void)webView;
    (void)navigation;
    (void)error;
    if (self.owner) {
        self.owner->handle_nav_state(false);
    }
}

- (WKWebView *)webView:(WKWebView *)webView
    createWebViewWithConfiguration:(WKWebViewConfiguration *)configuration
               forNavigationAction:(WKNavigationAction *)navigationAction
                    windowFeatures:(WKWindowFeatures *)windowFeatures {
    (void)configuration;
    (void)windowFeatures;
    // Keep single-tab UX: load target="_blank" links in the same WKWebView
    if (!navigationAction.targetFrame.isMainFrame && navigationAction.request.URL.absoluteString) {
        std::string url([navigationAction.request.URL.absoluteString UTF8String]);
        if (gox::is_allowed_navigation_url(url)) {
            [webView loadRequest:navigationAction.request];
        }
    }
    return nil;
}

- (void)observeValueForKeyPath:(NSString *)keyPath
                      ofObject:(id)object
                        change:(NSDictionary<NSKeyValueChangeKey, id> *)change
                       context:(void *)context {
    (void)change;
    (void)context;
    if (!self.owner || ![object isKindOfClass:[WKWebView class]]) return;
    WKWebView *wv = (WKWebView *)object;
    if ([keyPath isEqualToString:@"URL"]) {
        if (wv.URL.absoluteString) {
            self.owner->handle_url_changed([wv.URL.absoluteString UTF8String]);
        }
    } else if ([keyPath isEqualToString:@"title"]) {
        self.owner->handle_title_changed(wv.title ? [wv.title UTF8String] : "");
    } else if ([keyPath isEqualToString:@"canGoBack"] || [keyPath isEqualToString:@"canGoForward"]) {
        self.owner->emit_current_nav_state();
    }
}

@end

#endif // defined(__APPLE__)
