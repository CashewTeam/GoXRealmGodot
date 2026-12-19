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
#include <cstring>
#include <memory>
#include <mutex>
#include <string>
#include <vector>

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

namespace gox {

namespace {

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

        bool ok = false;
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

                NSRect content_rect = NSMakeRect(0, 0, width_, height_);
                webview_ = [[WKWebView alloc] initWithFrame:content_rect configuration:config];
                webview_.navigationDelegate = delegate_;
                webview_.UIDelegate = delegate_;
                webview_.customUserAgent = [NSString stringWithUTF8String:kMacDesktopUserAgent];

                // Observe KVO properties for SPA navigation (e.g. Bilibili pushState)
                [webview_ addObserver:delegate_ forKeyPath:@"URL" options:NSKeyValueObservingOptionNew context:nullptr];
                [webview_ addObserver:delegate_ forKeyPath:@"title" options:NSKeyValueObservingOptionNew context:nullptr];
                [webview_ addObserver:delegate_ forKeyPath:@"canGoBack" options:NSKeyValueObservingOptionNew context:nullptr];
                [webview_ addObserver:delegate_ forKeyPath:@"canGoForward" options:NSKeyValueObservingOptionNew context:nullptr];

                // Offscreen borderless window so WebKit keeps compositing layers without stealing focus
                NSRect win_rect = NSMakeRect(-20000, -20000, width_, height_);
                window_ = [[NSWindow alloc] initWithContentRect:win_rect
                                                      styleMask:NSWindowStyleMaskBorderless
                                                        backing:NSBackingStoreBuffered
                                                          defer:NO];
                window_.releasedWhenClosed = NO;
                window_.ignoresMouseEvents = YES;
                window_.excludedFromWindowsMenu = YES;
                window_.collectionBehavior = NSWindowCollectionBehaviorTransient | NSWindowCollectionBehaviorIgnoresCycle;
                window_.contentView = webview_;
                [window_ orderBack:nil];
            }
        });

        ok = (webview_ != nil && window_ != nil);
        return ok;
    }

    void resize(int width, int height) override {
        width = std::clamp(width, 64, 4096);
        height = std::clamp(height, 64, 4096);
        width_ = width;
        height_ = height;

        run_on_main_async_or_now(^{
            if (disposed_.load() || !window_ || !webview_) return;
            NSRect win_rect = NSMakeRect(-20000, -20000, width, height);
            [window_ setFrame:win_rect display:NO];
            [webview_ setFrame:NSMakeRect(0, 0, width, height)];
            prev_rgba_.clear();
            has_prev_rgba_ = false;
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

    void inject_pointer(PointerKind kind, float x, float y, PointerButton button, float wheel_y) override {
        run_on_main_async_or_now(^{
            if (disposed_.load() || !webview_ || !window_) return;
            const CGFloat wx = std::clamp<CGFloat>(x, 0.0, static_cast<CGFloat>(width_));
            const CGFloat wy = std::clamp<CGFloat>(static_cast<CGFloat>(height_) - y, 0.0, static_cast<CGFloat>(height_));
            NSPoint loc = NSMakePoint(wx, wy);
            NSTimeInterval ts = [[NSProcessInfo processInfo] systemUptime];
            NSView *target = [webview_ hitTest:loc] ?: webview_;

            if (kind == PointerKind::Wheel) {
                int32_t lines = static_cast<int32_t>(std::lround(wheel_y * 3.0f));
                CGEventRef cg = CGEventCreateScrollWheelEvent(
                    nullptr, kCGScrollEventUnitLine, 1, lines);
                if (cg) {
                    // eventWithCGEvent has no window. Undo AppKit's screen Y flip
                    // so locationInWindow is local to the offscreen WebView.
                    CGEventSetLocation(cg, CGPointMake(loc.x, NSMaxY(NSScreen.screens.firstObject.frame) - loc.y));
                    NSEvent *ev = [NSEvent eventWithCGEvent:cg];
                    CFRelease(cg);
                    if (ev) {
                        [target scrollWheel:ev];
                    }
                }
                return;
            }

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

        // Kick off an asynchronous WKWebView snapshot at ~30fps if none is in flight
        auto now = std::chrono::steady_clock::now();
        if (!snapshot_in_flight_.load() &&
            std::chrono::duration_cast<std::chrono::milliseconds>(now - last_snapshot_req_).count() >= 33) {
            last_snapshot_req_ = now;
            request_snapshot();
        }

        std::lock_guard<std::mutex> lock(frame_mu_);
        if (!frame_dirty_ || latest_frame_.width <= 0 || latest_frame_.height <= 0) {
            return false;
        }
        out_frame.width = latest_frame_.width;
        out_frame.height = latest_frame_.height;
        out_frame.rgba.swap(latest_frame_.rgba);
        if (latest_frame_.rgba.size() != out_frame.rgba.size()) {
            latest_frame_.rgba.resize(out_frame.rgba.size());
        }
        frame_dirty_ = false;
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
                    webview_ = nil;
                }
                if (window_) {
                    [window_ close];
                    window_ = nil;
                }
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
    void request_snapshot() {
        if (snapshot_in_flight_.exchange(true)) return;

        const int target_w = width_;
        const int target_h = height_;

        run_on_main_async_or_now(^{
            if (disposed_.load() || !webview_) {
                snapshot_in_flight_.store(false);
                return;
            }

            WKSnapshotConfiguration *cfg = [[WKSnapshotConfiguration alloc] init];
            cfg.rect = CGRectMake(0, 0, target_w, target_h);
            cfg.snapshotWidth = @(target_w);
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

        std::vector<uint8_t> rgba(static_cast<size_t>(w) * static_cast<size_t>(h) * 4u, 0);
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
            CGContextDrawImage(ctx, CGRectMake(0, 0, w, h), cg);
            CGContextRelease(ctx);

            // Dirty-frame skip at 1080p: avoid locking & GPU re-upload when pixels are unchanged
            if (has_prev_rgba_ && prev_rgba_.size() == rgba.size() &&
                std::memcmp(prev_rgba_.data(), rgba.data(), rgba.size()) == 0) {
                return;
            }
            prev_rgba_ = rgba;
            has_prev_rgba_ = true;

            std::lock_guard<std::mutex> lock(frame_mu_);
            latest_frame_.width = w;
            latest_frame_.height = h;
            latest_frame_.rgba.swap(rgba);
            frame_dirty_ = true;
        }
    }

    int width_ = 1280;
    int height_ = 720;
    WebViewCallbacks callbacks_;

    NSWindow *window_ = nil;
    WKWebView *webview_ = nil;
    GoxWKDelegate *delegate_ = nil;

    std::atomic<bool> disposed_{false};
    std::atomic<bool> snapshot_in_flight_{false};
    std::chrono::steady_clock::time_point last_snapshot_req_{};

    bool loading_ = false;
    bool left_down_ = false;
    NSInteger event_seq_ = 1;

    std::mutex frame_mu_;
    FrameBuffer latest_frame_;
    bool frame_dirty_ = false;
    std::vector<uint8_t> prev_rgba_;
    bool has_prev_rgba_ = false;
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
