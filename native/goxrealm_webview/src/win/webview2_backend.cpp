#if defined(_WIN32)

#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif

#include <windows.h>
#include <objbase.h>
#include <shlobj.h>
#include <eventtoken.h>
#include <d3d11.h>
#include <dxgi1_2.h>
#include <dcomp.h>
#include <WebView2.h>

#include <algorithm>
#include <atomic>
#include <cmath>
#include <cstdio>
#include <cstdint>
#include <cstring>
#include <deque>
#include <functional>
#include <memory>
#include <mutex>
#include <string>
#include <thread>
#include <vector>

#include "../gdext_api.h"
#include "../webview_backend.h"

namespace gox {

namespace {

constexpr UINT kMsgRunQueue = WM_APP + 101;
constexpr UINT_PTR kCaptureTimerId = 1;
constexpr UINT kCaptureIntervalMs = 33; // ~30 fps capture cadence
constexpr DWORD kPwRenderFullContent = 0x00000002;

const wchar_t *kDesktopUserAgent =
    L"Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 "
    L"(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36";

const wchar_t *kHostWindowClass = L"GoxRealmWebView2HostWnd";

// Explicit WebView2 IIDs (matches third_party/webview2/include/WebView2.h, avoids __uuidof / static lib dependency)
static constexpr GUID kIidWebView2Env3 =
    {0x80a22ae3, 0xbe7c, 0x4ce2, {0xaf, 0xe1, 0x5a, 0x50, 0x05, 0x6c, 0xde, 0xeb}};
static constexpr GUID kIidWebView2Settings2 =
    {0xee9a0f68, 0xf46c, 0x4e32, {0xac, 0x23, 0xef, 0x8c, 0xac, 0x22, 0x4d, 0x2a}};
static constexpr GUID kIidWebView2Controller =
    {0x4d00c0d1, 0x9434, 0x4eb6, {0x80, 0x78, 0x86, 0x97, 0xa5, 0x60, 0x33, 0x4f}};
static constexpr GUID kIidWebView2Controller3 =
    {0xf9614724, 0x5d2b, 0x41dc, {0xae, 0xf7, 0x73, 0xd6, 0x2b, 0x51, 0x54, 0x3b}};
static constexpr GUID kIidWebView2EnvOptions =
    {0x2fde08a8, 0x1e9a, 0x4766, {0x8c, 0x05, 0x95, 0xa9, 0xce, 0xb9, 0xd1, 0xc5}};
static constexpr GUID kIid_EnvCompleted =
    {0x4e8a3389, 0xc9d8, 0x4bd2, {0xb6, 0xb5, 0x12, 0x4f, 0xee, 0x6c, 0xc1, 0x4d}};
static constexpr GUID kIid_CompCtrlCompleted =
    {0x02fab84b, 0x1428, 0x4fb7, {0xad, 0x45, 0x1b, 0x2e, 0x64, 0x73, 0x61, 0x84}};
static constexpr GUID kIid_CtrlCompleted =
    {0x6c4819f3, 0xc9b7, 0x4260, {0x81, 0x27, 0xc9, 0xf5, 0xbd, 0xe7, 0xf6, 0x8c}};
static constexpr GUID kIid_NavStarting =
    {0x9adbe429, 0xf36d, 0x432b, {0x9d, 0xdc, 0xf8, 0x88, 0x1f, 0xbd, 0x76, 0xe3}};
static constexpr GUID kIid_SourceChanged =
    {0x3c067f9f, 0x5388, 0x4772, {0x8b, 0x48, 0x79, 0xf7, 0xef, 0x1a, 0xb3, 0x7c}};
static constexpr GUID kIid_HistoryChanged =
    {0xc79a420c, 0xefd9, 0x4058, {0x92, 0x95, 0x3e, 0x8b, 0x4b, 0xca, 0xb6, 0x45}};
static constexpr GUID kIid_NavCompleted =
    {0xd33a35bf, 0x1c49, 0x4f98, {0x93, 0xab, 0x00, 0x6e, 0x05, 0x33, 0xfe, 0x1c}};
static constexpr GUID kIid_TitleChanged =
    {0xf5f2b923, 0x953e, 0x4042, {0x9f, 0x95, 0xf3, 0xa1, 0x18, 0xe1, 0xaf, 0xd4}};
static constexpr GUID kIid_NewWindow =
    {0xd4c185fe, 0xc81c, 0x4989, {0x97, 0xaf, 0x2d, 0x3f, 0xa7, 0xab, 0x56, 0x51}};
static constexpr GUID kIid_WebMessage =
    {0x57213f19, 0x00e6, 0x49fa, {0x8e, 0x07, 0x89, 0x8e, 0xa0, 0x1e, 0xcb, 0xd2}};

// ============================================================================
// UTF-8 <-> UTF-16 helpers
// ============================================================================

std::wstring utf8_to_wide(const std::string &s) {
    if (s.empty()) return {};
    int len = MultiByteToWideChar(CP_UTF8, 0, s.data(), static_cast<int>(s.size()), nullptr, 0);
    if (len <= 0) return {};
    std::wstring out(static_cast<size_t>(len), L'\0');
    MultiByteToWideChar(CP_UTF8, 0, s.data(), static_cast<int>(s.size()), out.data(), len);
    return out;
}

std::string wide_to_utf8(const wchar_t *ws) {
    if (!ws || *ws == L'\0') return {};
    int len = WideCharToMultiByte(CP_UTF8, 0, ws, -1, nullptr, 0, nullptr, nullptr);
    if (len <= 1) return {};
    std::string out(static_cast<size_t>(len - 1), '\0');
    WideCharToMultiByte(CP_UTF8, 0, ws, -1, out.data(), len - 1, nullptr, nullptr);
    return out;
}

std::wstring get_module_directory() {
    HMODULE hmod = nullptr;
    if (!GetModuleHandleExW(
            GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
            reinterpret_cast<LPCWSTR>(&get_module_directory),
            &hmod)) {
        return {};
    }
    wchar_t buf[MAX_PATH * 2] = {};
    DWORD n = GetModuleFileNameW(hmod, buf, static_cast<DWORD>(std::size(buf)));
    if (n == 0 || n >= std::size(buf)) {
        return {};
    }
    std::wstring path(buf, n);
    size_t slash = path.find_last_of(L"\\/");
    if (slash != std::wstring::npos) {
        path.resize(slash);
    }
    return path;
}

std::wstring get_user_data_folder() {
    wchar_t *local_app_data = nullptr;
    std::wstring base;
    if (SUCCEEDED(SHGetKnownFolderPath(FOLDERID_LocalAppData, 0, nullptr, &local_app_data)) && local_app_data) {
        base = local_app_data;
        CoTaskMemFree(local_app_data);
    } else {
        wchar_t tmp[MAX_PATH] = {};
        DWORD n = GetTempPathW(MAX_PATH, tmp);
        base.assign(tmp, n);
    }
    if (!base.empty() && base.back() != L'\\') {
        base.push_back(L'\\');
    }
    base += L"GoXRealm\\WebView2Profile";
    return base;
}

// ============================================================================
// Minimal standard COM callback / options implementations (MSVC & MinGW safe)
// ============================================================================

template <typename TInterface, typename TArg0, typename TArg1>
class ComHandler2 final : public TInterface {
public:
    using Fn = std::function<HRESULT(TArg0, TArg1)>;
    ComHandler2(const GUID &iid, Fn fn) : iid_(iid), fn_(std::move(fn)) {}

    HRESULT STDMETHODCALLTYPE QueryInterface(REFIID riid, void **ppv) override {
        if (!ppv) return E_POINTER;
        if (riid == IID_IUnknown || riid == iid_) {
            *ppv = static_cast<TInterface *>(this);
            AddRef();
            return S_OK;
        }
        *ppv = nullptr;
        return E_NOINTERFACE;
    }

    ULONG STDMETHODCALLTYPE AddRef() override {
        return static_cast<ULONG>(++ref_count_);
    }

    ULONG STDMETHODCALLTYPE Release() override {
        ULONG r = static_cast<ULONG>(--ref_count_);
        if (r == 0) {
            delete this;
        }
        return r;
    }

    HRESULT STDMETHODCALLTYPE Invoke(TArg0 a0, TArg1 a1) override {
        return fn_ ? fn_(a0, a1) : S_OK;
    }

private:
    std::atomic<long> ref_count_{1};
    GUID iid_;
    Fn fn_;
};

// Minimal ICoreWebView2EnvironmentOptions for autoplay-without-gesture flag
class SimpleWebView2EnvironmentOptions final : public ICoreWebView2EnvironmentOptions {
public:
    explicit SimpleWebView2EnvironmentOptions(std::wstring args) : args_(std::move(args)) {}

    HRESULT STDMETHODCALLTYPE QueryInterface(REFIID riid, void **ppv) override {
        if (!ppv) return E_POINTER;
        if (riid == IID_IUnknown || riid == kIidWebView2EnvOptions) {
            *ppv = static_cast<ICoreWebView2EnvironmentOptions *>(this);
            AddRef();
            return S_OK;
        }
        *ppv = nullptr;
        return E_NOINTERFACE;
    }
    ULONG STDMETHODCALLTYPE AddRef() override { return static_cast<ULONG>(++ref_count_); }
    ULONG STDMETHODCALLTYPE Release() override {
        ULONG r = static_cast<ULONG>(--ref_count_);
        if (r == 0) delete this;
        return r;
    }

    HRESULT STDMETHODCALLTYPE get_AdditionalBrowserArguments(LPWSTR *value) override {
        if (!value) return E_POINTER;
        size_t bytes = (args_.size() + 1) * sizeof(wchar_t);
        *value = static_cast<LPWSTR>(CoTaskMemAlloc(bytes));
        if (!*value) return E_OUTOFMEMORY;
        std::memcpy(*value, args_.c_str(), bytes);
        return S_OK;
    }
    HRESULT STDMETHODCALLTYPE put_AdditionalBrowserArguments(LPCWSTR value) override {
        args_ = value ? value : L"";
        return S_OK;
    }
    HRESULT STDMETHODCALLTYPE get_Language(LPWSTR *value) override {
        if (!value) return E_POINTER;
        *value = nullptr;
        return S_OK;
    }
    HRESULT STDMETHODCALLTYPE put_Language(LPCWSTR) override { return S_OK; }
    HRESULT STDMETHODCALLTYPE get_TargetCompatibleBrowserVersion(LPWSTR *value) override {
        if (!value) return E_POINTER;
        static constexpr wchar_t kTargetVer[] = L"120.0.0.0";
        *value = static_cast<LPWSTR>(CoTaskMemAlloc(sizeof(kTargetVer)));
        if (!*value) return E_OUTOFMEMORY;
        std::memcpy(*value, kTargetVer, sizeof(kTargetVer));
        return S_OK;
    }
    HRESULT STDMETHODCALLTYPE put_TargetCompatibleBrowserVersion(LPCWSTR) override { return S_OK; }
    HRESULT STDMETHODCALLTYPE get_AllowSingleSignOnUsingOSPrimaryAccount(BOOL *allow) override {
        if (!allow) return E_POINTER;
        *allow = FALSE;
        return S_OK;
    }
    HRESULT STDMETHODCALLTYPE put_AllowSingleSignOnUsingOSPrimaryAccount(BOOL) override { return S_OK; }

private:
    std::atomic<long> ref_count_{1};
    std::wstring args_;
};

// Map Godot 4 @GlobalScope.Key values to Win32 VK_* codes.
UINT godot_key_to_vk(int64_t keycode) {
    if (keycode >= 'A' && keycode <= 'Z') return static_cast<UINT>(keycode);
    if (keycode >= 'a' && keycode <= 'z') return static_cast<UINT>(keycode - 'a' + 'A');
    if (keycode >= '0' && keycode <= '9') return static_cast<UINT>(keycode);
    if (keycode == 32) return VK_SPACE;

    switch (keycode) {
        case 4194305: return VK_ESCAPE;     // KEY_ESCAPE
        case 4194306: return VK_TAB;        // KEY_TAB
        case 4194308: return VK_BACK;       // KEY_BACKSPACE
        case 4194309: return VK_RETURN;     // KEY_ENTER
        case 4194310: return VK_RETURN;     // KEY_KP_ENTER
        case 4194311: return VK_INSERT;     // KEY_INSERT
        case 4194312: return VK_DELETE;     // KEY_DELETE
        case 4194317: return VK_HOME;       // KEY_HOME
        case 4194318: return VK_END;        // KEY_END
        case 4194319: return VK_LEFT;       // KEY_LEFT
        case 4194320: return VK_UP;         // KEY_UP
        case 4194321: return VK_RIGHT;      // KEY_RIGHT
        case 4194322: return VK_DOWN;       // KEY_DOWN
        case 4194323: return VK_PRIOR;      // KEY_PAGEUP
        case 4194324: return VK_NEXT;       // KEY_PAGEDOWN
        case 4194325: return VK_SHIFT;      // KEY_SHIFT
        case 4194326: return VK_CONTROL;    // KEY_CTRL
        case 4194328: return VK_MENU;       // KEY_ALT
        default: return 0;
    }
}

struct ChildFindCtx {
    HWND chrome_widget = nullptr;
    HWND render_widget = nullptr;
};

BOOL CALLBACK enum_webview_children(HWND hwnd, LPARAM lparam) {
    auto *ctx = reinterpret_cast<ChildFindCtx *>(lparam);
    wchar_t cls[128] = {};
    GetClassNameW(hwnd, cls, 128);
    if (wcscmp(cls, L"Chrome_RenderWidgetHostHWND") == 0) {
        ctx->render_widget = hwnd;
        return FALSE;
    }
    if (wcscmp(cls, L"Chrome_WidgetWin_1") == 0 && !ctx->chrome_widget) {
        ctx->chrome_widget = hwnd;
    }
    return TRUE;
}

HWND find_webview_input_hwnd(HWND root) {
    if (!root) return nullptr;
    ChildFindCtx ctx;
    EnumChildWindows(root, enum_webview_children, reinterpret_cast<LPARAM>(&ctx));
    if (ctx.render_widget) return ctx.render_widget;
    if (ctx.chrome_widget) return ctx.chrome_widget;
    return root;
}

using CreateEnvWithOptionsFn = HRESULT(STDAPICALLTYPE *)(
    PCWSTR browserExecutableFolder,
    PCWSTR userDataFolder,
    ICoreWebView2EnvironmentOptions *environmentOptions,
    ICoreWebView2CreateCoreWebView2EnvironmentCompletedHandler *environmentCreatedHandler);

// ============================================================================
// WindowsWebView2Backend
// ============================================================================

class WindowsWebView2Backend final : public IWebViewBackend {
public:
    WindowsWebView2Backend() = default;
    ~WindowsWebView2Backend() override { dispose(); }

    bool initialize(int width, int height, const WebViewCallbacks &callbacks) override {
        dispose();

        width_ = std::clamp(width, 64, 4096);
        height_ = std::clamp(height, 64, 4096);
        callbacks_ = callbacks;

        if (!load_webview2_loader()) {
            gd_log_error("GoxWebView (Win): failed to load WebView2Loader.dll.");
            return false;
        }

        stopping_.store(false);
        init_done_.store(false);
        init_ok_.store(false);

        ui_thread_ = std::thread([this]() { ui_thread_main(); });

        // Wait up to 3s for STA window creation (WebView2 env creation completes asynchronously on STA)
        for (int i = 0; i < 300 && !init_done_.load(); ++i) {
            Sleep(10);
        }

        if (!init_ok_.load()) {
            dispose();
            return false;
        }
        return true;
    }

    void resize(int width, int height) override {
        width = std::clamp(width, 64, 4096);
        height = std::clamp(height, 64, 4096);
        enqueue_task([this, width, height]() { apply_resize_on_ui(width, height); });
    }

    void load_url(const std::string &url) override {
        enqueue_task([this, url]() {
            pending_url_ = url;
            if (webview_) {
                std::wstring wurl = utf8_to_wide(url);
                webview_->Navigate(wurl.c_str());
                pending_url_.clear();
            }
        });
    }

    void go_back() override {
        enqueue_task([this]() {
            if (webview_) {
                BOOL can = FALSE;
                if (SUCCEEDED(webview_->get_CanGoBack(&can)) && can) {
                    webview_->GoBack();
                }
            }
        });
    }

    void go_forward() override {
        enqueue_task([this]() {
            if (webview_) {
                BOOL can = FALSE;
                if (SUCCEEDED(webview_->get_CanGoForward(&can)) && can) {
                    webview_->GoForward();
                }
            }
        });
    }

    void reload() override {
        enqueue_task([this]() {
            if (webview_) {
                webview_->Reload();
            }
        });
    }

    void eval_js(const std::string &script) override {
        enqueue_task([this, script]() {
            if (webview_) {
                std::wstring ws = utf8_to_wide(script);
                webview_->ExecuteScript(ws.c_str(), nullptr);
            } else {
                pending_scripts_.push_back(script);
            }
        });
    }

    void inject_pointer(PointerKind kind, float x, float y, PointerButton button, float wheel_y) override {
        enqueue_task([this, kind, x, y, button, wheel_y]() {
            apply_pointer_on_ui(kind, x, y, button, wheel_y);
        });
    }

    void inject_key(int64_t keycode, int64_t unicode, bool pressed) override {
        enqueue_task([this, keycode, unicode, pressed]() {
            apply_key_on_ui(keycode, unicode, pressed);
        });
    }

    bool poll_frame(FrameBuffer &out_frame) override {
        std::lock_guard<std::mutex> lock(frame_mu_);
        if (!frame_dirty_ || latest_frame_.width <= 0 || latest_frame_.height <= 0) {
            return false;
        }
        out_frame.width = latest_frame_.width;
        out_frame.height = latest_frame_.height;
        out_frame.rgba.swap(latest_frame_.rgba);
        // Ensure latest_frame_ keeps capacity for next capture without reallocation
        if (latest_frame_.rgba.size() != out_frame.rgba.size()) {
            latest_frame_.rgba.resize(out_frame.rgba.size());
        }
        frame_dirty_ = false;
        return true;
    }

    void dispose() override {
        stopping_.store(true);
        if (ui_thread_.joinable()) {
            HWND h = hwnd_.load();
            if (h) {
                PostMessageW(h, WM_CLOSE, 0, 0);
            }
            ui_thread_.join();
        }
        if (loader_module_) {
            FreeLibrary(loader_module_);
            loader_module_ = nullptr;
            create_env_fn_ = nullptr;
        }
    }

private:
    bool load_webview2_loader() {
        std::wstring dir = get_module_directory();
        if (!dir.empty()) {
            std::wstring full = dir + L"\\WebView2Loader.dll";
            loader_module_ = LoadLibraryW(full.c_str());
        }
        if (!loader_module_) {
            loader_module_ = LoadLibraryW(L"WebView2Loader.dll");
        }
        if (!loader_module_) {
            return false;
        }
        create_env_fn_ = reinterpret_cast<CreateEnvWithOptionsFn>(
            GetProcAddress(loader_module_, "CreateCoreWebView2EnvironmentWithOptions"));
        return create_env_fn_ != nullptr;
    }

    void enqueue_task(std::function<void()> fn) {
        if (stopping_.load()) return;
        {
            std::lock_guard<std::mutex> lock(queue_mu_);
            tasks_.push_back(std::move(fn));
        }
        HWND h = hwnd_.load();
        if (h) {
            PostMessageW(h, kMsgRunQueue, 0, 0);
        }
    }

    void drain_tasks_on_ui() {
        std::deque<std::function<void()>> batch;
        {
            std::lock_guard<std::mutex> lock(queue_mu_);
            batch.swap(tasks_);
        }
        for (auto &fn : batch) {
            if (stopping_.load()) break;
            fn();
        }
    }

    static LRESULT CALLBACK host_wnd_proc(HWND hwnd, UINT msg, WPARAM wparam, LPARAM lparam) {
        auto *self = reinterpret_cast<WindowsWebView2Backend *>(GetWindowLongPtrW(hwnd, GWLP_USERDATA));
        if (msg == WM_NCCREATE) {
            auto *cs = reinterpret_cast<CREATESTRUCTW *>(lparam);
            SetWindowLongPtrW(hwnd, GWLP_USERDATA, reinterpret_cast<LONG_PTR>(cs->lpCreateParams));
            return DefWindowProcW(hwnd, msg, wparam, lparam);
        }
        if (!self) {
            return DefWindowProcW(hwnd, msg, wparam, lparam);
        }
        switch (msg) {
            case kMsgRunQueue:
                self->drain_tasks_on_ui();
                return 0;
            case WM_TIMER:
                if (wparam == kCaptureTimerId) {
                    self->capture_frame_on_ui();
                }
                return 0;
            case WM_CLOSE:
                DestroyWindow(hwnd);
                return 0;
            case WM_DESTROY:
                KillTimer(hwnd, kCaptureTimerId);
                PostQuitMessage(0);
                return 0;
            default:
                return DefWindowProcW(hwnd, msg, wparam, lparam);
        }
    }

    void ui_thread_main() {
        // Lock this UI thread to Per-Monitor DPI Aware V2 so Windows 125%/150%/200% desktop
        // scaling never virtualizes or clips a 1920x1080 offscreen WebView2 host window.
        if (HMODULE user32 = GetModuleHandleW(L"user32.dll")) {
            using SetThreadDpiAwarenessContextFn = DPI_AWARENESS_CONTEXT(WINAPI *)(DPI_AWARENESS_CONTEXT);
            auto set_dpi_ctx = reinterpret_cast<SetThreadDpiAwarenessContextFn>(
                GetProcAddress(user32, "SetThreadDpiAwarenessContext"));
            if (set_dpi_ctx) {
                set_dpi_ctx(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);
            }
        }

        HRESULT hr_co = CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);
        bool did_co_init = SUCCEEDED(hr_co);

        HINSTANCE hinst = GetModuleHandleW(nullptr);
        WNDCLASSEXW wc = {};
        wc.cbSize = sizeof(wc);
        wc.lpfnWndProc = host_wnd_proc;
        wc.hInstance = hinst;
        wc.lpszClassName = kHostWindowClass;
        RegisterClassExW(&wc);

        // Offscreen, non-activating, taskbar-hidden window so DWM composes WebView2 continuously
        // without stealing focus or appearing on the desktop.
        HWND hwnd = CreateWindowExW(
            WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE | WS_EX_TRANSPARENT,
            kHostWindowClass,
            L"GoxRealmWebView2",
            WS_POPUP | WS_VISIBLE,
            -32000, -32000,
            width_, height_,
            nullptr, nullptr, hinst, this);

        if (!hwnd) {
            init_ok_.store(false);
            init_done_.store(true);
            if (did_co_init) CoUninitialize();
            return;
        }

        hwnd_.store(hwnd);
        create_capture_dib_on_ui(width_, height_);
        init_dcomp_on_ui(hwnd);
        start_webview2_creation_on_ui(hwnd);
        SetTimer(hwnd, kCaptureTimerId, kCaptureIntervalMs, nullptr);

        init_ok_.store(true);
        init_done_.store(true);

        MSG msg;
        while (GetMessageW(&msg, nullptr, 0, 0) > 0) {
            TranslateMessage(&msg);
            DispatchMessageW(&msg);
        }

        cleanup_ui_resources();
        hwnd_.store(nullptr);
        if (did_co_init) {
            CoUninitialize();
        }
    }

    void init_dcomp_on_ui(HWND hwnd) {
        D3D_FEATURE_LEVEL levels[] = {D3D_FEATURE_LEVEL_11_1, D3D_FEATURE_LEVEL_11_0};
        HRESULT hr = D3D11CreateDevice(
            nullptr, D3D_DRIVER_TYPE_HARDWARE, nullptr,
            D3D11_CREATE_DEVICE_BGRA_SUPPORT,
            levels, 2, D3D11_SDK_VERSION,
            &d3d_device_, nullptr, nullptr);
        if (FAILED(hr) || !d3d_device_) {
            return;
        }

        IDXGIDevice *dxgi = nullptr;
        if (FAILED(d3d_device_->QueryInterface(IID_PPV_ARGS(&dxgi))) || !dxgi) {
            return;
        }

        hr = DCompositionCreateDevice(dxgi, IID_PPV_ARGS(&dcomp_device_));
        dxgi->Release();
        if (FAILED(hr) || !dcomp_device_) {
            return;
        }

        if (SUCCEEDED(dcomp_device_->CreateTargetForHwnd(hwnd, TRUE, &dcomp_target_)) &&
            SUCCEEDED(dcomp_device_->CreateVisual(&dcomp_visual_))) {
            dcomp_target_->SetRoot(dcomp_visual_);
            dcomp_device_->Commit();
        }
    }

    void start_webview2_creation_on_ui(HWND hwnd) {
        std::wstring user_data = get_user_data_folder();
        auto *options = new SimpleWebView2EnvironmentOptions(
            L"--autoplay-policy=no-user-gesture-required "
            L"--force-device-scale-factor=1 "
            L"--disable-features=msWebOOUI,msPdfOOUI");

        auto *env_handler = new ComHandler2<
            ICoreWebView2CreateCoreWebView2EnvironmentCompletedHandler,
            HRESULT,
            ICoreWebView2Environment *>(
            kIid_EnvCompleted,
            [this, hwnd](HRESULT res, ICoreWebView2Environment *env) -> HRESULT {
                if (FAILED(res) || !env || stopping_.load()) {
                    gd_log_error("GoxWebView (Win): CreateCoreWebView2Environment failed.");
                    return S_OK;
                }
                env_ = env;
                env_->AddRef();

                // Prefer CompositionController (direct SendMouseInput without focus hijack)
                ICoreWebView2Environment3 *env3 = nullptr;
                if (dcomp_visual_ && SUCCEEDED(env_->QueryInterface(kIidWebView2Env3, reinterpret_cast<void **>(&env3))) && env3) {
                    auto *comp_handler = new ComHandler2<
                        ICoreWebView2CreateCoreWebView2CompositionControllerCompletedHandler,
                        HRESULT,
                        ICoreWebView2CompositionController *>(
                        kIid_CompCtrlCompleted,
                        [this](HRESULT hr, ICoreWebView2CompositionController *comp) -> HRESULT {
                            if (FAILED(hr) || !comp || stopping_.load()) {
                                // Fallback to classic controller
                                create_classic_controller_on_ui();
                                return S_OK;
                            }
                            composition_controller_ = comp;
                            composition_controller_->AddRef();
                            composition_controller_->put_RootVisualTarget(dcomp_visual_);
                            if (dcomp_device_) {
                                dcomp_device_->Commit();
                            }
                            ICoreWebView2Controller *ctrl = nullptr;
                            if (SUCCEEDED(composition_controller_->QueryInterface(kIidWebView2Controller, reinterpret_cast<void **>(&ctrl))) && ctrl) {
                                attach_controller_on_ui(ctrl);
                                ctrl->Release();
                            }
                            return S_OK;
                        });
                    env3->CreateCoreWebView2CompositionController(hwnd, comp_handler);
                    comp_handler->Release();
                    env3->Release();
                } else {
                    create_classic_controller_on_ui();
                }
                return S_OK;
            });

        HRESULT hr_env = create_env_fn_(nullptr, user_data.c_str(), options, env_handler);
        if (FAILED(hr_env)) {
            char buf[128];
            std::snprintf(buf, sizeof(buf),
                          "GoxWebView (Win): CreateCoreWebView2EnvironmentWithOptions failed hr=0x%08lX",
                          static_cast<unsigned long>(hr_env));
            gd_log_error(buf);
        }
        env_handler->Release();
        options->Release();
    }

    void create_classic_controller_on_ui() {
        HWND hwnd = hwnd_.load();
        if (!env_ || !hwnd || stopping_.load()) return;
        auto *ctrl_handler = new ComHandler2<
            ICoreWebView2CreateCoreWebView2ControllerCompletedHandler,
            HRESULT,
            ICoreWebView2Controller *>(
            kIid_CtrlCompleted,
            [this](HRESULT hr, ICoreWebView2Controller *ctrl) -> HRESULT {
                if (SUCCEEDED(hr) && ctrl && !stopping_.load()) {
                    attach_controller_on_ui(ctrl);
                }
                return S_OK;
            });
        env_->CreateCoreWebView2Controller(hwnd, ctrl_handler);
        ctrl_handler->Release();
    }

    void attach_controller_on_ui(ICoreWebView2Controller *ctrl) {
        controller_ = ctrl;
        controller_->AddRef();

        // Enforce 1:1 raw pixel rasterization regardless of Windows monitor DPI scaling
        // (125%/150%/200%) so 1920x1080 renders at exact 1920x1080 CSS & physical resolution.
        ICoreWebView2Controller3 *ctrl3 = nullptr;
        if (SUCCEEDED(controller_->QueryInterface(kIidWebView2Controller3, reinterpret_cast<void **>(&ctrl3))) && ctrl3) {
            ctrl3->put_ShouldDetectMonitorScaleChanges(FALSE);
            ctrl3->put_BoundsMode(COREWEBVIEW2_BOUNDS_MODE_USE_RAW_PIXELS);
            ctrl3->put_RasterizationScale(1.0);
            ctrl3->Release();
        }

        RECT bounds = {0, 0, width_, height_};
        controller_->put_Bounds(bounds);
        controller_->put_IsVisible(TRUE);

        if (FAILED(controller_->get_CoreWebView2(&webview_)) || !webview_) {
            return;
        }

        // Configure WebView2 settings + desktop User-Agent
        ICoreWebView2Settings *settings = nullptr;
        if (SUCCEEDED(webview_->get_Settings(&settings)) && settings) {
            settings->put_IsScriptEnabled(TRUE);
            settings->put_IsWebMessageEnabled(TRUE);
            settings->put_AreDefaultScriptDialogsEnabled(FALSE);
            settings->put_IsStatusBarEnabled(FALSE);
            settings->put_AreDevToolsEnabled(FALSE);
            settings->put_IsZoomControlEnabled(FALSE);

            ICoreWebView2Settings2 *settings2 = nullptr;
            if (SUCCEEDED(settings->QueryInterface(kIidWebView2Settings2, reinterpret_cast<void **>(&settings2))) && settings2) {
                settings2->put_UserAgent(kDesktopUserAgent);
                settings2->Release();
            }
            settings->Release();
        }

        // 1. NavigationStarting — block non-http(s) custom schemes (bilibili://, intent://, etc.)
        auto *nav_start = new ComHandler2<
            ICoreWebView2NavigationStartingEventHandler,
            ICoreWebView2 *,
            ICoreWebView2NavigationStartingEventArgs *>(
            kIid_NavStarting,
            [this](ICoreWebView2 *, ICoreWebView2NavigationStartingEventArgs *args) -> HRESULT {
                LPWSTR wuri = nullptr;
                if (SUCCEEDED(args->get_Uri(&wuri)) && wuri) {
                    std::string uri = wide_to_utf8(wuri);
                    CoTaskMemFree(wuri);
                    if (!is_allowed_navigation_url(uri)) {
                        args->put_Cancel(TRUE);
                        return S_OK;
                    }
                }
                loading_ = true;
                notify_nav_state();
                return S_OK;
            });
        webview_->add_NavigationStarting(nav_start, &tok_nav_start_);
        nav_start->Release();

        // 2. SourceChanged — catches Bilibili SPA pushState & normal navigations
        auto *src_changed = new ComHandler2<
            ICoreWebView2SourceChangedEventHandler,
            ICoreWebView2 *,
            ICoreWebView2SourceChangedEventArgs *>(
            kIid_SourceChanged,
            [this](ICoreWebView2 *sender, ICoreWebView2SourceChangedEventArgs *) -> HRESULT {
                LPWSTR wuri = nullptr;
                if (SUCCEEDED(sender->get_Source(&wuri)) && wuri) {
                    std::string uri = wide_to_utf8(wuri);
                    CoTaskMemFree(wuri);
                    if (callbacks_.on_url_changed) {
                        callbacks_.on_url_changed(uri);
                    }
                }
                notify_nav_state();
                return S_OK;
            });
        webview_->add_SourceChanged(src_changed, &tok_src_changed_);
        src_changed->Release();

        // 3. HistoryChanged
        auto *hist_changed = new ComHandler2<
            ICoreWebView2HistoryChangedEventHandler,
            ICoreWebView2 *,
            IUnknown *>(
            kIid_HistoryChanged,
            [this](ICoreWebView2 *, IUnknown *) -> HRESULT {
                notify_nav_state();
                return S_OK;
            });
        webview_->add_HistoryChanged(hist_changed, &tok_hist_changed_);
        hist_changed->Release();

        // 4. NavigationCompleted
        auto *nav_done = new ComHandler2<
            ICoreWebView2NavigationCompletedEventHandler,
            ICoreWebView2 *,
            ICoreWebView2NavigationCompletedEventArgs *>(
            kIid_NavCompleted,
            [this](ICoreWebView2 *sender, ICoreWebView2NavigationCompletedEventArgs *) -> HRESULT {
                loading_ = false;
                LPWSTR wuri = nullptr;
                if (SUCCEEDED(sender->get_Source(&wuri)) && wuri) {
                    std::string uri = wide_to_utf8(wuri);
                    CoTaskMemFree(wuri);
                    if (callbacks_.on_url_changed) {
                        callbacks_.on_url_changed(uri);
                    }
                }
                notify_nav_state();
                return S_OK;
            });
        webview_->add_NavigationCompleted(nav_done, &tok_nav_done_);
        nav_done->Release();

        // 5. DocumentTitleChanged
        auto *title_changed = new ComHandler2<
            ICoreWebView2DocumentTitleChangedEventHandler,
            ICoreWebView2 *,
            IUnknown *>(
            kIid_TitleChanged,
            [this](ICoreWebView2 *sender, IUnknown *) -> HRESULT {
                LPWSTR wtitle = nullptr;
                if (SUCCEEDED(sender->get_DocumentTitle(&wtitle)) && wtitle) {
                    std::string title = wide_to_utf8(wtitle);
                    CoTaskMemFree(wtitle);
                    if (callbacks_.on_title_changed) {
                        callbacks_.on_title_changed(title);
                    }
                }
                return S_OK;
            });
        webview_->add_DocumentTitleChanged(title_changed, &tok_title_changed_);
        title_changed->Release();

        // 6. NewWindowRequested — keep single-tab UX by redirecting target="_blank" in-place
        auto *new_win = new ComHandler2<
            ICoreWebView2NewWindowRequestedEventHandler,
            ICoreWebView2 *,
            ICoreWebView2NewWindowRequestedEventArgs *>(
            kIid_NewWindow,
            [this](ICoreWebView2 *sender, ICoreWebView2NewWindowRequestedEventArgs *args) -> HRESULT {
                args->put_Handled(TRUE);
                LPWSTR wuri = nullptr;
                if (SUCCEEDED(args->get_Uri(&wuri)) && wuri) {
                    std::string uri = wide_to_utf8(wuri);
                    if (is_allowed_navigation_url(uri)) {
                        sender->Navigate(wuri);
                    }
                    CoTaskMemFree(wuri);
                }
                return S_OK;
            });
        webview_->add_NewWindowRequested(new_win, &tok_new_win_);
        new_win->Release();

        // 7. WebMessageReceived — window.chrome.webview.postMessage(...)
        auto *web_msg = new ComHandler2<
            ICoreWebView2WebMessageReceivedEventHandler,
            ICoreWebView2 *,
            ICoreWebView2WebMessageReceivedEventArgs *>(
            kIid_WebMessage,
            [this](ICoreWebView2 *, ICoreWebView2WebMessageReceivedEventArgs *args) -> HRESULT {
                LPWSTR wmsg = nullptr;
                HRESULT hr = args->TryGetWebMessageAsString(&wmsg);
                if (FAILED(hr) || !wmsg) {
                    hr = args->get_WebMessageAsJson(&wmsg);
                }
                if (SUCCEEDED(hr) && wmsg) {
                    std::string msg = wide_to_utf8(wmsg);
                    CoTaskMemFree(wmsg);
                    if (callbacks_.on_web_message) {
                        callbacks_.on_web_message(msg);
                    }
                }
                return S_OK;
            });
        webview_->add_WebMessageReceived(web_msg, &tok_web_msg_);
        web_msg->Release();

        // Flush any queued navigation or JS calls issued before WebView2 finished initializing
        if (!pending_url_.empty()) {
            std::wstring wurl = utf8_to_wide(pending_url_);
            pending_url_.clear();
            webview_->Navigate(wurl.c_str());
        }
        if (!pending_scripts_.empty()) {
            for (const auto &s : pending_scripts_) {
                std::wstring ws = utf8_to_wide(s);
                webview_->ExecuteScript(ws.c_str(), nullptr);
            }
            pending_scripts_.clear();
        }
    }

    void notify_nav_state() {
        if (!webview_ || !callbacks_.on_nav_state_changed) return;
        BOOL can_back = FALSE;
        BOOL can_fwd = FALSE;
        webview_->get_CanGoBack(&can_back);
        webview_->get_CanGoForward(&can_fwd);
        callbacks_.on_nav_state_changed(can_back != FALSE, can_fwd != FALSE, loading_);
    }

    void create_capture_dib_on_ui(int width, int height) {
        destroy_capture_dib_on_ui();
        HDC screen_dc = GetDC(nullptr);
        mem_dc_ = CreateCompatibleDC(screen_dc);
        ReleaseDC(nullptr, screen_dc);

        BITMAPINFO bmi = {};
        bmi.bmiHeader.biSize = sizeof(BITMAPINFOHEADER);
        bmi.bmiHeader.biWidth = width;
        bmi.bmiHeader.biHeight = -height; // top-down
        bmi.bmiHeader.biPlanes = 1;
        bmi.bmiHeader.biBitCount = 32;
        bmi.bmiHeader.biCompression = BI_RGB;

        dib_bitmap_ = CreateDIBSection(mem_dc_, &bmi, DIB_RGB_COLORS, &dib_bits_, nullptr, 0);
        if (dib_bitmap_) {
            old_bitmap_ = SelectObject(mem_dc_, dib_bitmap_);
            dib_w_ = width;
            dib_h_ = height;
            prev_bgra_.clear();
            has_prev_bgra_ = false;
        }
    }

    void destroy_capture_dib_on_ui() {
        if (mem_dc_ && old_bitmap_) {
            SelectObject(mem_dc_, old_bitmap_);
            old_bitmap_ = nullptr;
        }
        if (dib_bitmap_) {
            DeleteObject(dib_bitmap_);
            dib_bitmap_ = nullptr;
        }
        if (mem_dc_) {
            DeleteDC(mem_dc_);
            mem_dc_ = nullptr;
        }
        dib_bits_ = nullptr;
        dib_w_ = 0;
        dib_h_ = 0;
    }

    void apply_resize_on_ui(int width, int height) {
        width_ = width;
        height_ = height;
        HWND hwnd = hwnd_.load();
        if (hwnd) {
            SetWindowPos(hwnd, nullptr, -32000, -32000, width_, height_,
                         SWP_NOZORDER | SWP_NOACTIVATE | SWP_NOSENDCHANGING);
        }
        if (controller_) {
            RECT bounds = {0, 0, width_, height_};
            controller_->put_Bounds(bounds);
        }
        create_capture_dib_on_ui(width_, height_);
    }

    void apply_pointer_on_ui(PointerKind kind, float x, float y, PointerButton button, float wheel_y) {
        const LONG px = static_cast<LONG>(std::clamp(std::lround(x), 0L, static_cast<long>(width_ - 1)));
        const LONG py = static_cast<LONG>(std::clamp(std::lround(y), 0L, static_cast<long>(height_ - 1)));
        POINT pt{px, py};

        auto update_mask = [&](bool down) {
            UINT32 bit = 0;
            if (button == PointerButton::Left) bit = COREWEBVIEW2_MOUSE_EVENT_VIRTUAL_KEYS_LEFT_BUTTON;
            else if (button == PointerButton::Right) bit = COREWEBVIEW2_MOUSE_EVENT_VIRTUAL_KEYS_RIGHT_BUTTON;
            else if (button == PointerButton::Middle) bit = COREWEBVIEW2_MOUSE_EVENT_VIRTUAL_KEYS_MIDDLE_BUTTON;
            if (down) mouse_vk_mask_ |= bit;
            else mouse_vk_mask_ &= ~bit;
        };

        if (composition_controller_) {
            COREWEBVIEW2_MOUSE_EVENT_KIND ev_kind = COREWEBVIEW2_MOUSE_EVENT_KIND_MOVE;
            UINT32 mouse_data = 0;

            switch (kind) {
                case PointerKind::Move:
                    ev_kind = COREWEBVIEW2_MOUSE_EVENT_KIND_MOVE;
                    break;
                case PointerKind::Down:
                    update_mask(true);
                    if (button == PointerButton::Right) ev_kind = COREWEBVIEW2_MOUSE_EVENT_KIND_RIGHT_BUTTON_DOWN;
                    else if (button == PointerButton::Middle) ev_kind = COREWEBVIEW2_MOUSE_EVENT_KIND_MIDDLE_BUTTON_DOWN;
                    else ev_kind = COREWEBVIEW2_MOUSE_EVENT_KIND_LEFT_BUTTON_DOWN;
                    break;
                case PointerKind::Up:
                    update_mask(false);
                    if (button == PointerButton::Right) ev_kind = COREWEBVIEW2_MOUSE_EVENT_KIND_RIGHT_BUTTON_UP;
                    else if (button == PointerButton::Middle) ev_kind = COREWEBVIEW2_MOUSE_EVENT_KIND_MIDDLE_BUTTON_UP;
                    else ev_kind = COREWEBVIEW2_MOUSE_EVENT_KIND_LEFT_BUTTON_UP;
                    break;
                case PointerKind::Wheel:
                    ev_kind = COREWEBVIEW2_MOUSE_EVENT_KIND_WHEEL;
                    mouse_data = static_cast<UINT32>(static_cast<int32_t>(std::lround(wheel_y * WHEEL_DELTA)));
                    break;
            }

            composition_controller_->SendMouseInput(
                ev_kind,
                static_cast<COREWEBVIEW2_MOUSE_EVENT_VIRTUAL_KEYS>(mouse_vk_mask_),
                mouse_data,
                pt);
            return;
        }

        // Classic controller fallback
        HWND target = find_webview_input_hwnd(hwnd_.load());
        if (!target) return;
        LPARAM lp = MAKELPARAM(px, py);
        switch (kind) {
            case PointerKind::Move:
                PostMessageW(target, WM_MOUSEMOVE, 0, lp);
                break;
            case PointerKind::Down:
                PostMessageW(target,
                             button == PointerButton::Right ? WM_RBUTTONDOWN : WM_LBUTTONDOWN,
                             button == PointerButton::Right ? MK_RBUTTON : MK_LBUTTON, lp);
                break;
            case PointerKind::Up:
                PostMessageW(target,
                             button == PointerButton::Right ? WM_RBUTTONUP : WM_LBUTTONUP,
                             0, lp);
                break;
            case PointerKind::Wheel: {
                SHORT delta = static_cast<SHORT>(std::lround(wheel_y * WHEEL_DELTA));
                PostMessageW(target, WM_MOUSEWHEEL, MAKEWPARAM(0, delta), lp);
                break;
            }
        }
    }

    void apply_key_on_ui(int64_t keycode, int64_t unicode, bool pressed) {
        HWND target = find_webview_input_hwnd(hwnd_.load());
        if (!target) return;

        UINT vk = godot_key_to_vk(keycode);
        UINT scan = vk ? MapVirtualKeyW(vk, MAPVK_VK_TO_VSC) : 0;

        if (vk != 0) {
            LPARAM lp = 1 | (static_cast<LPARAM>(scan & 0xFF) << 16);
            if (!pressed) {
                lp |= (1LL << 30) | (1LL << 31);
            }
            PostMessageW(target, pressed ? WM_KEYDOWN : WM_KEYUP, static_cast<WPARAM>(vk), lp);
        }

        if (pressed && unicode >= 32 && unicode <= 0xFFFF) {
            LPARAM lp = 1 | (static_cast<LPARAM>(scan & 0xFF) << 16);
            PostMessageW(target, WM_CHAR, static_cast<WPARAM>(unicode), lp);
        }
    }

    void capture_frame_on_ui() {
        HWND hwnd = hwnd_.load();
        if (!hwnd || !mem_dc_ || !dib_bits_ || !webview_ || dib_w_ <= 0 || dib_h_ <= 0) {
            return;
        }

        BOOL ok = PrintWindow(hwnd, mem_dc_, kPwRenderFullContent);
        if (!ok) {
            return;
        }

        const int w = dib_w_;
        const int h = dib_h_;
        const size_t pixel_count = static_cast<size_t>(w) * static_cast<size_t>(h);
        const size_t byte_count = pixel_count * 4u;

        // Dirty-frame skip: if the captured DIB matches the previous frame byte-for-byte,
        // skip BGRA->RGBA swizzle, lock acquisition, and Godot GPU texture upload.
        if (has_prev_bgra_ && prev_bgra_.size() == byte_count &&
            std::memcmp(prev_bgra_.data(), dib_bits_, byte_count) == 0) {
            return;
        }

        prev_bgra_.resize(byte_count);
        std::memcpy(prev_bgra_.data(), dib_bits_, byte_count);
        has_prev_bgra_ = true;

        // Swizzle BGRA -> RGBA off-lock on the STA thread (32-bit word loop auto-vectorizes under -O3).
        ui_rgba_scratch_.resize(byte_count);
        const auto *src32 = static_cast<const uint32_t *>(dib_bits_);
        auto *dst32 = reinterpret_cast<uint32_t *>(ui_rgba_scratch_.data());
        for (size_t i = 0; i < pixel_count; ++i) {
            const uint32_t p = src32[i];
            dst32[i] = ((p & 0x00FF0000u) >> 16) |
                       (p & 0x0000FF00u) |
                       ((p & 0x000000FFu) << 16) |
                       0xFF000000u;
        }

        // Hold frame_mu_ only for O(1) vector swap so Godot main thread never stalls.
        {
            std::lock_guard<std::mutex> lock(frame_mu_);
            latest_frame_.width = w;
            latest_frame_.height = h;
            latest_frame_.rgba.swap(ui_rgba_scratch_);
            frame_dirty_ = true;
        }
    }

    void cleanup_ui_resources() {
        if (webview_) {
            webview_->remove_NavigationStarting(tok_nav_start_);
            webview_->remove_SourceChanged(tok_src_changed_);
            webview_->remove_HistoryChanged(tok_hist_changed_);
            webview_->remove_NavigationCompleted(tok_nav_done_);
            webview_->remove_DocumentTitleChanged(tok_title_changed_);
            webview_->remove_NewWindowRequested(tok_new_win_);
            webview_->remove_WebMessageReceived(tok_web_msg_);
            webview_->Release();
            webview_ = nullptr;
        }
        if (controller_) {
            controller_->Close();
            controller_->Release();
            controller_ = nullptr;
        }
        if (composition_controller_) {
            composition_controller_->Release();
            composition_controller_ = nullptr;
        }
        if (env_) {
            env_->Release();
            env_ = nullptr;
        }
        if (dcomp_visual_) {
            dcomp_visual_->Release();
            dcomp_visual_ = nullptr;
        }
        if (dcomp_target_) {
            dcomp_target_->Release();
            dcomp_target_ = nullptr;
        }
        if (dcomp_device_) {
            dcomp_device_->Release();
            dcomp_device_ = nullptr;
        }
        if (d3d_device_) {
            d3d_device_->Release();
            d3d_device_ = nullptr;
        }
        destroy_capture_dib_on_ui();
    }

    int width_ = 1280;
    int height_ = 720;
    WebViewCallbacks callbacks_;

    HMODULE loader_module_ = nullptr;
    CreateEnvWithOptionsFn create_env_fn_ = nullptr;

    std::thread ui_thread_;
    std::atomic<bool> stopping_{false};
    std::atomic<bool> init_done_{false};
    std::atomic<bool> init_ok_{false};
    std::atomic<HWND> hwnd_{nullptr};

    std::mutex queue_mu_;
    std::deque<std::function<void()>> tasks_;

    // UI-thread-owned D3D11 / DirectComposition / WebView2 objects
    ID3D11Device *d3d_device_ = nullptr;
    IDCompositionDevice *dcomp_device_ = nullptr;
    IDCompositionTarget *dcomp_target_ = nullptr;
    IDCompositionVisual *dcomp_visual_ = nullptr;

    ICoreWebView2Environment *env_ = nullptr;
    ICoreWebView2Controller *controller_ = nullptr;
    ICoreWebView2CompositionController *composition_controller_ = nullptr;
    ICoreWebView2 *webview_ = nullptr;

    EventRegistrationToken tok_nav_start_ = {};
    EventRegistrationToken tok_src_changed_ = {};
    EventRegistrationToken tok_hist_changed_ = {};
    EventRegistrationToken tok_nav_done_ = {};
    EventRegistrationToken tok_title_changed_ = {};
    EventRegistrationToken tok_new_win_ = {};
    EventRegistrationToken tok_web_msg_ = {};

    bool loading_ = false;
    UINT32 mouse_vk_mask_ = 0;
    std::string pending_url_;
    std::vector<std::string> pending_scripts_;

    // Offscreen capture DIB & UI-thread scratch buffers (zero lock contention during swizzle)
    HDC mem_dc_ = nullptr;
    HBITMAP dib_bitmap_ = nullptr;
    HGDIOBJ old_bitmap_ = nullptr;
    void *dib_bits_ = nullptr;
    int dib_w_ = 0;
    int dib_h_ = 0;
    std::vector<uint8_t> prev_bgra_;
    bool has_prev_bgra_ = false;
    std::vector<uint8_t> ui_rgba_scratch_;

    // Shared captured frame buffer
    std::mutex frame_mu_;
    FrameBuffer latest_frame_;
    bool frame_dirty_ = false;
};

} // namespace

std::unique_ptr<IWebViewBackend> create_platform_webview_backend() {
    return std::make_unique<WindowsWebView2Backend>();
}

} // namespace gox

#endif // defined(_WIN32)
