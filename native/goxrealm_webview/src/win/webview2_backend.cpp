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
#include <roapi.h>
#include <winstring.h>
#include <windows.graphics.capture.h>
#include <windows.graphics.capture.interop.h>
#include <windows.graphics.directx.direct3d11.h>
#include <WebView2.h>

// MUST have external/global linkage (NOT anonymous namespace!), otherwise GCC -O3 -fdevirtualize
// assumes no external COM implementation can exist and replaces GetInterface() with __cxa_pure_virtual!
struct IDirect3DDxgiInterfaceAccess : public ::IUnknown {
    virtual HRESULT STDMETHODCALLTYPE GetInterface(REFIID iid, void **p) = 0;
};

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
constexpr UINT kMsgStartInit = WM_APP + 102;
constexpr UINT kMsgShutdown = WM_APP + 103;
constexpr UINT_PTR kFallbackCaptureTimerId = 1;
constexpr UINT kCaptureIntervalMs = 33; // ~30 fps capture cadence
constexpr DWORD kPwRenderFullContent = 0x00000002;
constexpr size_t kMaxTaskQueueSize = 256;
constexpr size_t kMaxPendingScripts = 64;

const wchar_t *kDesktopUserAgent =
    L"Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 "
    L"(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36";

const wchar_t *kHostWindowClass = L"GoxRealmWebView2HostWnd";

// Explicit WebView2 IIDs (matches third_party/webview2/include/WebView2.h)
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

// Explicit Windows.Graphics.Capture & Direct3D11 interop IIDs
static constexpr GUID kIidWgcInterop =
    {0x3628e81b, 0x3cac, 0x4c60, {0xb7, 0xf4, 0x23, 0xce, 0x0e, 0x0c, 0x33, 0x56}};
static constexpr GUID kIidWgcItem =
    {0x79c3f95b, 0x31f7, 0x4ec2, {0xa4, 0x64, 0x63, 0x2e, 0xf5, 0xd3, 0x07, 0x60}};
static constexpr GUID kIidWgcPoolStatics2 =
    {0x589b103f, 0x6bbc, 0x5df5, {0xa9, 0x91, 0x02, 0xe2, 0x8b, 0x3b, 0x66, 0xd5}};
static constexpr GUID kIidWgcSession2 =
    {0x2c39ae40, 0x7d2e, 0x5044, {0x80, 0x4e, 0x8b, 0x67, 0x99, 0xd4, 0xcf, 0x9e}};
static constexpr GUID kIidWgcSession3 =
    {0xf2cdd966, 0x22ae, 0x5ea1, {0x95, 0x96, 0x3a, 0x28, 0x93, 0x44, 0xc3, 0xbe}};
static constexpr GUID kIidWinRtD3DDevice =
    {0xa37624ab, 0x8d5f, 0x4650, {0x9d, 0x3e, 0x9e, 0xae, 0x3d, 0x9b, 0xc6, 0x70}};
static constexpr GUID kIidDxgiAccess =
    {0xa9b3d012, 0x3df2, 0x4ee3, {0xb8, 0xd1, 0x86, 0x95, 0xf4, 0x57, 0xd3, 0xc1}};
static constexpr GUID kIidD3D11Texture2D =
    {0x6f15aaf2, 0xd208, 0x4e89, {0x9a, 0xb4, 0x48, 0x95, 0x35, 0xd3, 0x4f, 0x9c}};
static constexpr GUID kIidWinRtClosable =
    {0x30d5a829, 0x7fa4, 0x4026, {0x83, 0xbb, 0xd7, 0x5b, 0xae, 0x4e, 0xa9, 0x9e}};

// Dynamically loaded WinRT / D3D11 interop functions (keeps DLL import table pure Win32)
struct WinRtCaptureProcs {
    using RoInitializeFn = HRESULT(WINAPI *)(RO_INIT_TYPE);
    using RoUninitializeFn = void(WINAPI *)();
    using RoGetActivationFactoryFn = HRESULT(WINAPI *)(HSTRING, REFIID, void **);
    using WindowsCreateStringFn = HRESULT(WINAPI *)(PCNZWCH, UINT32, HSTRING *);
    using WindowsDeleteStringFn = HRESULT(WINAPI *)(HSTRING);
    using CreateDirect3D11DeviceFromDXGIDeviceFn = HRESULT(WINAPI *)(IDXGIDevice *, IInspectable **);

    RoInitializeFn ro_init = nullptr;
    RoUninitializeFn ro_uninit = nullptr;
    RoGetActivationFactoryFn ro_get_factory = nullptr;
    WindowsCreateStringFn str_create = nullptr;
    WindowsDeleteStringFn str_delete = nullptr;
    CreateDirect3D11DeviceFromDXGIDeviceFn create_winrt_d3d = nullptr;
    bool ok = false;
};

const WinRtCaptureProcs &get_winrt_procs() {
    static WinRtCaptureProcs s_procs = []() {
        WinRtCaptureProcs p;
        HMODULE combase = LoadLibraryW(L"combase.dll");
        HMODULE d3d11 = LoadLibraryW(L"d3d11.dll");
        if (combase && d3d11) {
            p.ro_init = reinterpret_cast<WinRtCaptureProcs::RoInitializeFn>(
                GetProcAddress(combase, "RoInitialize"));
            p.ro_uninit = reinterpret_cast<WinRtCaptureProcs::RoUninitializeFn>(
                GetProcAddress(combase, "RoUninitialize"));
            p.ro_get_factory = reinterpret_cast<WinRtCaptureProcs::RoGetActivationFactoryFn>(
                GetProcAddress(combase, "RoGetActivationFactory"));
            p.str_create = reinterpret_cast<WinRtCaptureProcs::WindowsCreateStringFn>(
                GetProcAddress(combase, "WindowsCreateString"));
            p.str_delete = reinterpret_cast<WinRtCaptureProcs::WindowsDeleteStringFn>(
                GetProcAddress(combase, "WindowsDeleteString"));
            p.create_winrt_d3d = reinterpret_cast<WinRtCaptureProcs::CreateDirect3D11DeviceFromDXGIDeviceFn>(
                GetProcAddress(d3d11, "CreateDirect3D11DeviceFromDXGIDevice"));
            p.ok = p.ro_init && p.ro_uninit && p.ro_get_factory &&
                   p.str_create && p.str_delete && p.create_winrt_d3d;
        }
        return p;
    }();
    return s_procs;
}

// ============================================================================
// UTF-8 <-> UTF-16 & path helpers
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
    SHCreateDirectoryExW(nullptr, base.c_str(), nullptr);
    return base;
}

using CreateEnvWithOptionsFn = HRESULT(STDAPICALLTYPE *)(
    PCWSTR browserExecutableFolder,
    PCWSTR userDataFolder,
    ICoreWebView2EnvironmentOptions *environmentOptions,
    ICoreWebView2CreateCoreWebView2EnvironmentCompletedHandler *environmentCreatedHandler);

CreateEnvWithOptionsFn get_create_env_fn() {
    static std::mutex s_mu;
    static HMODULE s_mod = nullptr;
    static CreateEnvWithOptionsFn s_fn = nullptr;

    std::lock_guard<std::mutex> lock(s_mu);
    if (s_fn) return s_fn;

    std::wstring dir = get_module_directory();
    if (!dir.empty()) {
        std::wstring full = dir + L"\\WebView2Loader.dll";
        s_mod = LoadLibraryW(full.c_str());
    }
    if (!s_mod) {
        s_mod = LoadLibraryW(L"WebView2Loader.dll");
    }
    if (s_mod) {
        s_fn = reinterpret_cast<CreateEnvWithOptionsFn>(
            GetProcAddress(s_mod, "CreateCoreWebView2EnvironmentWithOptions"));
    }
    return s_fn;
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

UINT godot_key_to_vk(int64_t keycode) {
    if (keycode >= 'A' && keycode <= 'Z') return static_cast<UINT>(keycode);
    if (keycode >= 'a' && keycode <= 'z') return static_cast<UINT>(keycode - 'a' + 'A');
    if (keycode >= '0' && keycode <= '9') return static_cast<UINT>(keycode);
    if (keycode == 32) return VK_SPACE;

    switch (keycode) {
        case 4194305: return VK_ESCAPE;
        case 4194306: return VK_TAB;
        case 4194308: return VK_BACK;
        case 4194309: return VK_RETURN;
        case 4194310: return VK_RETURN;
        case 4194311: return VK_INSERT;
        case 4194312: return VK_DELETE;
        case 4194317: return VK_HOME;
        case 4194318: return VK_END;
        case 4194319: return VK_LEFT;
        case 4194320: return VK_UP;
        case 4194321: return VK_RIGHT;
        case 4194322: return VK_DOWN;
        case 4194323: return VK_PRIOR;
        case 4194324: return VK_NEXT;
        case 4194325: return VK_SHIFT;
        case 4194326: return VK_CONTROL;
        case 4194328: return VK_MENU;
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

// ============================================================================
// Ref-counted WebView2 Session:
// - Non-blocking STA UI thread (WebView2 + coalesced input + COM re-entrancy guard)
// - Dedicated Windows.Graphics.Capture (Direct3D11CaptureFramePool::CreateFreeThreaded)
//   worker thread for zero-PrintWindow, zero-DWM-stall 1080p hardware frame capture
// - Automatic non-reentrant PrintWindow fallback on legacy systems lacking borderless WGC
// ============================================================================

class WebView2Session final : public std::enable_shared_from_this<WebView2Session> {
public:
    WebView2Session(int width, int height, WebViewCallbacks callbacks, CreateEnvWithOptionsFn create_env_fn)
        : width_(width), height_(height), target_w_(width), target_h_(height),
          callbacks_(std::move(callbacks)), create_env_fn_(create_env_fn) {}

    void start_async() {
        auto self = shared_from_this();
        std::thread([self]() { self->sta_thread_main(); }).detach();
    }

    void request_shutdown() {
        stopping_.store(true);
        {
            std::lock_guard<std::mutex> lock(cb_mu_);
            callbacks_ = {};
        }
        {
            std::lock_guard<std::mutex> lock(queue_mu_);
            tasks_.clear();
            has_coalesced_move_ = false;
            has_coalesced_wheel_ = false;
        }
        HWND h = hwnd_.load();
        if (h) {
            PostMessageW(h, kMsgShutdown, 0, 0);
        }
    }

    void enqueue_task(std::function<void(WebView2Session &)> fn) {
        if (stopping_.load()) return;
        {
            std::lock_guard<std::mutex> lock(queue_mu_);
            if (tasks_.size() >= kMaxTaskQueueSize) {
                tasks_.pop_front();
            }
            tasks_.push_back(std::move(fn));
        }
        post_single_wake();
    }

    void enqueue_pointer(PointerKind kind, float x, float y, PointerButton button, float wheel_y) {
        if (stopping_.load()) return;
        if (kind == PointerKind::Move) {
            {
                std::lock_guard<std::mutex> lock(queue_mu_);
                coalesced_move_x_ = x;
                coalesced_move_y_ = y;
                coalesced_move_btn_ = button;
                has_coalesced_move_ = true;
            }
            post_single_wake();
            return;
        }
        if (kind == PointerKind::Wheel) {
            {
                std::lock_guard<std::mutex> lock(queue_mu_);
                coalesced_wheel_x_ = x;
                coalesced_wheel_y_pos_ = y;
                coalesced_wheel_delta_ += wheel_y;
                has_coalesced_wheel_ = true;
            }
            post_single_wake();
            return;
        }
        // Button Down / Up preserve exact sequence ordering
        enqueue_task([kind, x, y, button](WebView2Session &s) {
            s.apply_pointer_on_ui(kind, x, y, button, 0.0f);
        });
    }

    bool poll_frame_and_logs(FrameBuffer &out_frame) {
        {
            std::vector<std::string> errs;
            {
                std::lock_guard<std::mutex> lock(log_mu_);
                if (!pending_errors_.empty()) {
                    errs.swap(pending_errors_);
                }
            }
            for (const auto &e : errs) {
                gd_log_error(e);
            }
        }

        std::lock_guard<std::mutex> lock(frame_mu_);
        if (!frame_dirty_ || latest_frame_.width <= 0 || latest_frame_.height <= 0) {
            return false;
        }
        out_frame.width = latest_frame_.width;
        out_frame.height = latest_frame_.height;
        out_frame.rgba.swap(latest_frame_.rgba);
        frame_dirty_ = false;
        return true;
    }

    void navigate_on_ui(const std::string &url) {
        pending_url_ = url;
        if (webview_) {
            std::wstring wurl = utf8_to_wide(url);
            webview_->Navigate(wurl.c_str());
            pending_url_.clear();
        }
    }

    void go_back_on_ui() {
        if (webview_) {
            BOOL can = FALSE;
            if (SUCCEEDED(webview_->get_CanGoBack(&can)) && can) {
                webview_->GoBack();
            }
        }
    }

    void go_forward_on_ui() {
        if (webview_) {
            BOOL can = FALSE;
            if (SUCCEEDED(webview_->get_CanGoForward(&can)) && can) {
                webview_->GoForward();
            }
        }
    }

    void reload_on_ui() {
        if (webview_) {
            webview_->Reload();
        }
    }

    void eval_js_on_ui(const std::string &script) {
        if (webview_) {
            std::wstring ws = utf8_to_wide(script);
            webview_->ExecuteScript(ws.c_str(), nullptr);
        } else if (pending_scripts_.size() < kMaxPendingScripts) {
            pending_scripts_.push_back(script);
        }
    }

    void apply_resize_on_ui(int width, int height) {
        width_ = width;
        height_ = height;
        target_w_.store(width);
        target_h_.store(height);

        HWND hwnd = hwnd_.load();
        if (hwnd) {
            if (wgc_active_.load()) {
                SetWindowPos(hwnd, HWND_BOTTOM, 0, 0, width_, height_,
                             SWP_NOACTIVATE | SWP_NOSENDCHANGING);
            } else {
                SetWindowPos(hwnd, nullptr, -32000, -32000, width_, height_,
                             SWP_NOZORDER | SWP_NOACTIVATE | SWP_NOSENDCHANGING);
            }
        }
        if (controller_) {
            RECT bounds = {0, 0, width_, height_};
            controller_->put_Bounds(bounds);
        }
        if (!wgc_active_.load()) {
            create_capture_dib_on_ui(width_, height_);
        }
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

private:
    void post_single_wake() {
        HWND h = hwnd_.load();
        if (!h) return;
        if (!wake_posted_.exchange(true)) {
            if (!PostMessageW(h, kMsgRunQueue, 0, 0)) {
                wake_posted_.store(false);
            }
        }
    }

    void defer_error(const std::string &msg) {
        std::lock_guard<std::mutex> lock(log_mu_);
        if (pending_errors_.size() < 16) {
            pending_errors_.push_back(msg);
        }
    }

    void emit_url(const std::string &url) {
        std::function<void(const std::string &)> fn;
        {
            std::lock_guard<std::mutex> lock(cb_mu_);
            fn = callbacks_.on_url_changed;
        }
        if (fn && !stopping_.load()) fn(url);
    }

    void emit_title(const std::string &title) {
        std::function<void(const std::string &)> fn;
        {
            std::lock_guard<std::mutex> lock(cb_mu_);
            fn = callbacks_.on_title_changed;
        }
        if (fn && !stopping_.load()) fn(title);
    }

    void emit_nav(bool can_back, bool can_fwd, bool loading) {
        std::function<void(bool, bool, bool)> fn;
        {
            std::lock_guard<std::mutex> lock(cb_mu_);
            fn = callbacks_.on_nav_state_changed;
        }
        if (fn && !stopping_.load()) fn(can_back, can_fwd, loading);
    }

    void emit_web_message(const std::string &payload) {
        std::function<void(const std::string &)> fn;
        {
            std::lock_guard<std::mutex> lock(cb_mu_);
            fn = callbacks_.on_web_message;
        }
        if (fn && !stopping_.load()) fn(payload);
    }

    void drain_tasks_on_ui() {
        // COM STA re-entrancy guard: outgoing COM calls (SendMouseInput / ExecuteScript) can pump
        // Win32 messages via COM's message filter. Never re-enter dispatch while a COM call is active!
        if (in_sta_dispatch_) {
            reentrant_wake_needed_ = true;
            return;
        }
        in_sta_dispatch_ = true;
        wake_posted_.store(false);

        std::deque<std::function<void(WebView2Session &)>> batch;
        bool do_move = false;
        float move_x = 0.0f, move_y = 0.0f;
        PointerButton move_btn = PointerButton::None;

        bool do_wheel = false;
        float wheel_x = 0.0f, wheel_y = 0.0f, wheel_delta = 0.0f;

        {
            std::lock_guard<std::mutex> lock(queue_mu_);
            batch.swap(tasks_);
            if (has_coalesced_move_) {
                do_move = true;
                move_x = coalesced_move_x_;
                move_y = coalesced_move_y_;
                move_btn = coalesced_move_btn_;
                has_coalesced_move_ = false;
            }
            if (has_coalesced_wheel_) {
                do_wheel = true;
                wheel_x = coalesced_wheel_x_;
                wheel_y = coalesced_wheel_y_pos_;
                wheel_delta = coalesced_wheel_delta_;
                coalesced_wheel_delta_ = 0.0f;
                has_coalesced_wheel_ = false;
            }
        }

        // Flush latest coalesced pointer move first so subsequent clicks land at exact cursor position
        if (do_move && !stopping_.load()) {
            apply_pointer_on_ui(PointerKind::Move, move_x, move_y, move_btn, 0.0f);
        }

        for (auto &fn : batch) {
            if (stopping_.load()) break;
            fn(*this);
        }

        if (do_wheel && !stopping_.load() && std::fabs(wheel_delta) > 1e-4f) {
            apply_pointer_on_ui(PointerKind::Wheel, wheel_x, wheel_y, PointerButton::None, wheel_delta);
        }

        in_sta_dispatch_ = false;

        bool more_pending = reentrant_wake_needed_;
        reentrant_wake_needed_ = false;
        if (!more_pending) {
            std::lock_guard<std::mutex> lock(queue_mu_);
            more_pending = !tasks_.empty() || has_coalesced_move_ || has_coalesced_wheel_;
        }
        if (more_pending && !stopping_.load()) {
            post_single_wake();
        }
    }

    static LRESULT CALLBACK host_wnd_proc(HWND hwnd, UINT msg, WPARAM wparam, LPARAM lparam) {
        auto *self = reinterpret_cast<WebView2Session *>(GetWindowLongPtrW(hwnd, GWLP_USERDATA));
        if (msg == WM_NCCREATE) {
            auto *cs = reinterpret_cast<CREATESTRUCTW *>(lparam);
            SetWindowLongPtrW(hwnd, GWLP_USERDATA, reinterpret_cast<LONG_PTR>(cs->lpCreateParams));
            return DefWindowProcW(hwnd, msg, wparam, lparam);
        }
        if (!self) {
            return DefWindowProcW(hwnd, msg, wparam, lparam);
        }
        switch (msg) {
            case kMsgStartInit:
                self->on_start_init_msg(hwnd);
                return 0;
            case kMsgRunQueue:
                self->drain_tasks_on_ui();
                return 0;
            case WM_TIMER:
                if (wparam == kFallbackCaptureTimerId && !self->stopping_.load() && !self->wgc_active_.load()) {
                    self->capture_frame_fallback_on_ui();
                }
                return 0;
            case kMsgShutdown:
            case WM_CLOSE:
                self->perform_shutdown_on_ui(hwnd);
                return 0;
            case WM_DESTROY:
                KillTimer(hwnd, kFallbackCaptureTimerId);
                PostQuitMessage(0);
                return 0;
            default:
                return DefWindowProcW(hwnd, msg, wparam, lparam);
        }
    }

    void sta_thread_main() {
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

        if (stopping_.load()) {
            if (did_co_init) CoUninitialize();
            return;
        }

        HINSTANCE hinst = GetModuleHandleW(nullptr);
        WNDCLASSEXW wc = {};
        wc.cbSize = sizeof(wc);
        wc.lpfnWndProc = host_wnd_proc;
        wc.hInstance = hinst;
        wc.lpszClassName = kHostWindowClass;
        RegisterClassExW(&wc);

        // Create hidden layered click-through tool window initially (NO WS_VISIBLE!).
        // With LWA_ALPHA = 1 at HWND_BOTTOM, DWM continuously composes DirectComposition visuals
        // for zero-stall Windows.Graphics.Capture while remaining 100% invisible & click-through.
        HWND hwnd = CreateWindowExW(
            WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE | WS_EX_TRANSPARENT | WS_EX_LAYERED,
            kHostWindowClass,
            L"GoxRealmWebView2",
            WS_POPUP,
            0, 0,
            width_, height_,
            nullptr, nullptr, hinst, this);

        if (!hwnd) {
            defer_error("GoxWebView (Win): CreateWindowExW failed.");
            if (did_co_init) CoUninitialize();
            return;
        }

        SetLayeredWindowAttributes(hwnd, 0, 1, LWA_ALPHA);
        hwnd_.store(hwnd);

        if (stopping_.load()) {
            DestroyWindow(hwnd);
            hwnd_.store(nullptr);
            if (did_co_init) CoUninitialize();
            return;
        }

        PostMessageW(hwnd, kMsgStartInit, 0, 0);

        MSG msg;
        while (GetMessageW(&msg, nullptr, 0, 0) > 0) {
            TranslateMessage(&msg);
            DispatchMessageW(&msg);
        }

        cleanup_com_and_dib_on_ui();
        hwnd_.store(nullptr);
        if (did_co_init) {
            CoUninitialize();
        }
    }

    void on_start_init_msg(HWND hwnd) {
        if (stopping_.load()) {
            perform_shutdown_on_ui(hwnd);
            return;
        }

        SetWindowPos(hwnd, HWND_BOTTOM, 0, 0, width_, height_, SWP_NOACTIVATE | SWP_SHOWWINDOW);
        init_dcomp_on_ui(hwnd);

        // Launch dedicated Windows.Graphics.Capture (CreateFreeThreaded) background capture thread
        if (try_start_wgc_capture(hwnd)) {
            wgc_active_.store(true);
        } else {
            // Legacy fallback: move off-monitor and use non-reentrant PrintWindow timer
            wgc_active_.store(false);
            LONG_PTR ex = GetWindowLongPtrW(hwnd, GWL_EXSTYLE);
            SetWindowLongPtrW(hwnd, GWL_EXSTYLE, ex & ~static_cast<LONG_PTR>(WS_EX_LAYERED));
            SetWindowPos(hwnd, nullptr, -32000, -32000, width_, height_,
                         SWP_NOZORDER | SWP_NOACTIVATE | SWP_FRAMECHANGED);
            create_capture_dib_on_ui(width_, height_);
            SetTimer(hwnd, kFallbackCaptureTimerId, kCaptureIntervalMs, nullptr);
        }

        start_webview2_creation_on_ui(hwnd);
        drain_tasks_on_ui();
    }

    // ========================================================================
    // Dedicated Windows.Graphics.Capture Worker Thread (zero STA / DWM stalls)
    // ========================================================================

    bool try_start_wgc_capture(HWND hwnd) {
        const auto &procs = get_winrt_procs();
        if (!procs.ok) return false;

        // Probe borderless WGC support (IGraphicsCaptureSession3, Win10 20348+ / Win11)
        HSTRING hs_item = nullptr;
        static constexpr wchar_t kItemClass[] = L"Windows.Graphics.Capture.GraphicsCaptureItem";
        if (FAILED(procs.str_create(kItemClass, static_cast<UINT32>(std::size(kItemClass) - 1), &hs_item))) {
            return false;
        }
        IGraphicsCaptureItemInterop *interop = nullptr;
        HRESULT hr = procs.ro_get_factory(hs_item, kIidWgcInterop, reinterpret_cast<void **>(&interop));
        procs.str_delete(hs_item);
        if (FAILED(hr) || !interop) {
            return false;
        }

        ABI::Windows::Graphics::Capture::IGraphicsCaptureItem *probe_item = nullptr;
        hr = interop->CreateForWindow(hwnd, kIidWgcItem, reinterpret_cast<void **>(&probe_item));
        interop->Release();
        if (FAILED(hr) || !probe_item) {
            return false;
        }
        probe_item->Release();

        auto self = shared_from_this();
        std::thread([self, hwnd]() { self->wgc_capture_thread_main(hwnd); }).detach();
        return true;
    }

    void wgc_capture_thread_main(HWND hwnd) {
        const auto &procs = get_winrt_procs();
        HRESULT hr_ro = procs.ro_init(RO_INIT_MULTITHREADED);
        bool did_ro_init = SUCCEEDED(hr_ro);

        ID3D11Device *d3d = nullptr;
        ID3D11DeviceContext *ctx = nullptr;
        D3D_FEATURE_LEVEL levels[] = {D3D_FEATURE_LEVEL_11_1, D3D_FEATURE_LEVEL_11_0};

        IDXGIDevice *dxgi = nullptr;
        IInspectable *insp_dev = nullptr;
        ABI::Windows::Graphics::DirectX::Direct3D11::IDirect3DDevice *winrt_dev = nullptr;
        IGraphicsCaptureItemInterop *interop = nullptr;
        ABI::Windows::Graphics::Capture::IGraphicsCaptureItem *item = nullptr;
        ABI::Windows::Graphics::Capture::IDirect3D11CaptureFramePoolStatics2 *pool_statics = nullptr;
        ABI::Windows::Graphics::Capture::IDirect3D11CaptureFramePool *pool = nullptr;
        ABI::Windows::Graphics::Capture::IGraphicsCaptureSession *session = nullptr;
        ID3D11Texture2D *staging_tex = nullptr;
        UINT staging_w = 0;
        UINT staging_h = 0;
        int pool_w = target_w_.load();
        int pool_h = target_h_.load();

        auto cleanup_wgc = [&]() {
            if (staging_tex) { staging_tex->Release(); staging_tex = nullptr; }
            if (session) {
                ABI::Windows::Foundation::IClosable *closable = nullptr;
                if (SUCCEEDED(session->QueryInterface(kIidWinRtClosable, reinterpret_cast<void **>(&closable))) && closable) {
                    closable->Close();
                    closable->Release();
                }
                session->Release();
                session = nullptr;
            }
            if (pool) {
                ABI::Windows::Foundation::IClosable *closable = nullptr;
                if (SUCCEEDED(pool->QueryInterface(kIidWinRtClosable, reinterpret_cast<void **>(&closable))) && closable) {
                    closable->Close();
                    closable->Release();
                }
                pool->Release();
                pool = nullptr;
            }
            if (pool_statics) { pool_statics->Release(); pool_statics = nullptr; }
            if (item) { item->Release(); item = nullptr; }
            if (interop) { interop->Release(); interop = nullptr; }
            if (winrt_dev) { winrt_dev->Release(); winrt_dev = nullptr; }
            if (insp_dev) { insp_dev->Release(); insp_dev = nullptr; }
            if (dxgi) { dxgi->Release(); dxgi = nullptr; }
            if (ctx) { ctx->Release(); ctx = nullptr; }
            if (d3d) { d3d->Release(); d3d = nullptr; }
            if (did_ro_init) { procs.ro_uninit(); }
        };

        if (FAILED(D3D11CreateDevice(
                nullptr, D3D_DRIVER_TYPE_HARDWARE, nullptr,
                D3D11_CREATE_DEVICE_BGRA_SUPPORT,
                levels, 2, D3D11_SDK_VERSION,
                &d3d, nullptr, &ctx)) || !d3d || !ctx) {
            cleanup_wgc();
            return;
        }

        if (FAILED(d3d->QueryInterface(IID_PPV_ARGS(&dxgi))) || !dxgi ||
            FAILED(procs.create_winrt_d3d(dxgi, &insp_dev)) || !insp_dev ||
            FAILED(insp_dev->QueryInterface(kIidWinRtD3DDevice, reinterpret_cast<void **>(&winrt_dev))) || !winrt_dev) {
            cleanup_wgc();
            return;
        }

        HSTRING hs_item = nullptr;
        static constexpr wchar_t kItemClass[] = L"Windows.Graphics.Capture.GraphicsCaptureItem";
        procs.str_create(kItemClass, static_cast<UINT32>(std::size(kItemClass) - 1), &hs_item);
        procs.ro_get_factory(hs_item, kIidWgcInterop, reinterpret_cast<void **>(&interop));
        procs.str_delete(hs_item);
        if (!interop || FAILED(interop->CreateForWindow(hwnd, kIidWgcItem, reinterpret_cast<void **>(&item))) || !item) {
            cleanup_wgc();
            return;
        }

        HSTRING hs_pool = nullptr;
        static constexpr wchar_t kPoolClass[] = L"Windows.Graphics.Capture.Direct3D11CaptureFramePool";
        procs.str_create(kPoolClass, static_cast<UINT32>(std::size(kPoolClass) - 1), &hs_pool);
        procs.ro_get_factory(hs_pool, kIidWgcPoolStatics2, reinterpret_cast<void **>(&pool_statics));
        procs.str_delete(hs_pool);
        if (!pool_statics) {
            cleanup_wgc();
            return;
        }

        ABI::Windows::Graphics::SizeInt32 init_sz{pool_w, pool_h};
        if (FAILED(pool_statics->CreateFreeThreaded(
                winrt_dev,
                ABI::Windows::Graphics::DirectX::DirectXPixelFormat_B8G8R8A8UIntNormalized,
                2, init_sz, &pool)) || !pool) {
            cleanup_wgc();
            return;
        }

        if (FAILED(pool->CreateCaptureSession(item, &session)) || !session) {
            cleanup_wgc();
            return;
        }

        // Disable mouse cursor & yellow capture border
        ABI::Windows::Graphics::Capture::IGraphicsCaptureSession2 *s2 = nullptr;
        if (SUCCEEDED(session->QueryInterface(kIidWgcSession2, reinterpret_cast<void **>(&s2))) && s2) {
            s2->put_IsCursorCaptureEnabled(false);
            s2->Release();
        }
        ABI::Windows::Graphics::Capture::IGraphicsCaptureSession3 *s3 = nullptr;
        if (SUCCEEDED(session->QueryInterface(kIidWgcSession3, reinterpret_cast<void **>(&s3))) && s3) {
            s3->put_IsBorderRequired(false);
            s3->Release();
        }

        if (FAILED(session->StartCapture())) {
            cleanup_wgc();
            return;
        }

        std::vector<uint8_t> rgba_scratch;

        while (!stopping_.load() && IsWindow(hwnd)) {
            const int want_w = target_w_.load();
            const int want_h = target_h_.load();
            if (want_w != pool_w || want_h != pool_h) {
                pool_w = want_w;
                pool_h = want_h;
                ABI::Windows::Graphics::SizeInt32 new_sz{pool_w, pool_h};
                pool->Recreate(
                    winrt_dev,
                    ABI::Windows::Graphics::DirectX::DirectXPixelFormat_B8G8R8A8UIntNormalized,
                    2, new_sz);
            }

            // Drain pool to keep only the single freshest frame (zero queue lag!)
            ABI::Windows::Graphics::Capture::IDirect3D11CaptureFrame *latest = nullptr;
            while (!stopping_.load()) {
                ABI::Windows::Graphics::Capture::IDirect3D11CaptureFrame *next = nullptr;
                if (FAILED(pool->TryGetNextFrame(&next)) || !next) {
                    break;
                }
                if (latest) {
                    latest->Release();
                }
                latest = next;
            }

            if (latest && !stopping_.load()) {
                ABI::Windows::Graphics::DirectX::Direct3D11::IDirect3DSurface *surf = nullptr;
                if (SUCCEEDED(latest->get_Surface(&surf)) && surf) {
                    IDirect3DDxgiInterfaceAccess *acc = nullptr;
                    if (SUCCEEDED(surf->QueryInterface(kIidDxgiAccess, reinterpret_cast<void **>(&acc))) && acc) {
                        ID3D11Texture2D *frame_tex = nullptr;
                        if (SUCCEEDED(acc->GetInterface(kIidD3D11Texture2D, reinterpret_cast<void **>(&frame_tex))) && frame_tex) {
                            D3D11_TEXTURE2D_DESC desc = {};
                            frame_tex->GetDesc(&desc);
                            if (desc.Width >= 64 && desc.Height >= 64) {
                                if (!staging_tex || staging_w != desc.Width || staging_h != desc.Height) {
                                    if (staging_tex) {
                                        staging_tex->Release();
                                        staging_tex = nullptr;
                                    }
                                    D3D11_TEXTURE2D_DESC sd = desc;
                                    sd.Usage = D3D11_USAGE_STAGING;
                                    sd.BindFlags = 0;
                                    sd.CPUAccessFlags = D3D11_CPU_ACCESS_READ;
                                    sd.MiscFlags = 0;
                                    if (SUCCEEDED(d3d->CreateTexture2D(&sd, nullptr, &staging_tex))) {
                                        staging_w = desc.Width;
                                        staging_h = desc.Height;
                                    }
                                }

                                if (staging_tex) {
                                    ctx->CopyResource(staging_tex, frame_tex);
                                    D3D11_MAPPED_SUBRESOURCE mapped = {};
                                    if (SUCCEEDED(ctx->Map(staging_tex, 0, D3D11_MAP_READ, 0, &mapped))) {
                                        const UINT w = staging_w;
                                        const UINT h = staging_h;
                                        const size_t out_bytes = static_cast<size_t>(w) * static_cast<size_t>(h) * 4u;
                                        rgba_scratch.resize(out_bytes);

                                        bool non_empty = false;
                                        for (UINT row = 0; row < h; ++row) {
                                            const auto *src32 = reinterpret_cast<const uint32_t *>(
                                                static_cast<const uint8_t *>(mapped.pData) + static_cast<size_t>(row) * mapped.RowPitch);
                                            auto *dst32 = reinterpret_cast<uint32_t *>(
                                                rgba_scratch.data() + static_cast<size_t>(row) * static_cast<size_t>(w) * 4u);
                                            for (UINT col = 0; col < w; ++col) {
                                                const uint32_t p = src32[col];
                                                if (p != 0) non_empty = true;
                                                dst32[col] = ((p & 0x00FF0000u) >> 16) |
                                                             (p & 0x0000FF00u) |
                                                             ((p & 0x000000FFu) << 16) |
                                                             0xFF000000u;
                                            }
                                        }
                                        ctx->Unmap(staging_tex, 0);

                                        if (non_empty && !stopping_.load()) {
                                            std::lock_guard<std::mutex> lock(frame_mu_);
                                            latest_frame_.width = static_cast<int>(w);
                                            latest_frame_.height = static_cast<int>(h);
                                            latest_frame_.rgba.swap(rgba_scratch);
                                            frame_dirty_ = true;
                                        }
                                    }
                                }
                            }
                            frame_tex->Release();
                        }
                        acc->Release();
                    }
                    surf->Release();
                }
                latest->Release();
            }

            // ~30-40 fps drain cadence, zero STA or main-thread work
            Sleep(25);
        }

        cleanup_wgc();
    }

    // ========================================================================
    // STA Teardown & WebView2 Initialization
    // ========================================================================

    void perform_shutdown_on_ui(HWND hwnd) {
        if (shutdown_started_) return;
        shutdown_started_ = true;
        stopping_.store(true);
        KillTimer(hwnd, kFallbackCaptureTimerId);
        // Critical WebView2 teardown order: close controller & release COM BEFORE DestroyWindow(hwnd)!
        cleanup_com_and_dib_on_ui();
        DestroyWindow(hwnd);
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
            L"--disable-background-timer-throttling "
            L"--disable-renderer-backgrounding "
            L"--disable-backgrounding-occluded-windows "
            L"--disable-features=msWebOOUI,msPdfOOUI,CalculateNativeWinOcclusion");

        std::weak_ptr<WebView2Session> weak_self = shared_from_this();
        auto *env_handler = new ComHandler2<
            ICoreWebView2CreateCoreWebView2EnvironmentCompletedHandler,
            HRESULT,
            ICoreWebView2Environment *>(
            kIid_EnvCompleted,
            [weak_self, hwnd](HRESULT res, ICoreWebView2Environment *env) -> HRESULT {
                auto self = weak_self.lock();
                if (!self || self->stopping_.load()) return S_OK;
                if (FAILED(res) || !env) {
                    char buf[128];
                    std::snprintf(buf, sizeof(buf),
                                  "GoxWebView (Win): CreateCoreWebView2Environment callback failed hr=0x%08lX",
                                  static_cast<unsigned long>(res));
                    self->defer_error(buf);
                    return S_OK;
                }
                self->env_ = env;
                self->env_->AddRef();

                ICoreWebView2Environment3 *env3 = nullptr;
                if (self->dcomp_visual_ &&
                    SUCCEEDED(self->env_->QueryInterface(kIidWebView2Env3, reinterpret_cast<void **>(&env3))) && env3) {
                    auto *comp_handler = new ComHandler2<
                        ICoreWebView2CreateCoreWebView2CompositionControllerCompletedHandler,
                        HRESULT,
                        ICoreWebView2CompositionController *>(
                        kIid_CompCtrlCompleted,
                        [weak_self](HRESULT hr, ICoreWebView2CompositionController *comp) -> HRESULT {
                            auto s = weak_self.lock();
                            if (!s || s->stopping_.load()) return S_OK;
                            if (FAILED(hr) || !comp) {
                                s->create_classic_controller_on_ui();
                                return S_OK;
                            }
                            s->composition_controller_ = comp;
                            s->composition_controller_->AddRef();
                            s->composition_controller_->put_RootVisualTarget(s->dcomp_visual_);
                            if (s->dcomp_device_) {
                                s->dcomp_device_->Commit();
                            }
                            ICoreWebView2Controller *ctrl = nullptr;
                            if (SUCCEEDED(s->composition_controller_->QueryInterface(
                                    kIidWebView2Controller, reinterpret_cast<void **>(&ctrl))) && ctrl) {
                                s->attach_controller_on_ui(ctrl);
                                ctrl->Release();
                            }
                            return S_OK;
                        });
                    env3->CreateCoreWebView2CompositionController(hwnd, comp_handler);
                    comp_handler->Release();
                    env3->Release();
                } else {
                    self->create_classic_controller_on_ui();
                }
                return S_OK;
            });

        HRESULT hr_env = create_env_fn_(nullptr, user_data.c_str(), options, env_handler);
        if (FAILED(hr_env)) {
            char buf[128];
            std::snprintf(buf, sizeof(buf),
                          "GoxWebView (Win): CreateCoreWebView2EnvironmentWithOptions failed hr=0x%08lX",
                          static_cast<unsigned long>(hr_env));
            defer_error(buf);
        }
        env_handler->Release();
        options->Release();
    }

    void create_classic_controller_on_ui() {
        HWND hwnd = hwnd_.load();
        if (!env_ || !hwnd || stopping_.load()) return;
        std::weak_ptr<WebView2Session> weak_self = shared_from_this();
        auto *ctrl_handler = new ComHandler2<
            ICoreWebView2CreateCoreWebView2ControllerCompletedHandler,
            HRESULT,
            ICoreWebView2Controller *>(
            kIid_CtrlCompleted,
            [weak_self](HRESULT hr, ICoreWebView2Controller *ctrl) -> HRESULT {
                auto s = weak_self.lock();
                if (s && SUCCEEDED(hr) && ctrl && !s->stopping_.load()) {
                    s->attach_controller_on_ui(ctrl);
                }
                return S_OK;
            });
        env_->CreateCoreWebView2Controller(hwnd, ctrl_handler);
        ctrl_handler->Release();
    }

    void attach_controller_on_ui(ICoreWebView2Controller *ctrl) {
        if (stopping_.load()) {
            ctrl->Close();
            return;
        }
        controller_ = ctrl;
        controller_->AddRef();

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

        std::weak_ptr<WebView2Session> weak_self = shared_from_this();

        auto *nav_start = new ComHandler2<
            ICoreWebView2NavigationStartingEventHandler,
            ICoreWebView2 *,
            ICoreWebView2NavigationStartingEventArgs *>(
            kIid_NavStarting,
            [weak_self](ICoreWebView2 *, ICoreWebView2NavigationStartingEventArgs *args) -> HRESULT {
                auto s = weak_self.lock();
                if (!s || s->stopping_.load()) return S_OK;
                LPWSTR wuri = nullptr;
                if (SUCCEEDED(args->get_Uri(&wuri)) && wuri) {
                    std::string uri = wide_to_utf8(wuri);
                    CoTaskMemFree(wuri);
                    if (!is_allowed_navigation_url(uri)) {
                        args->put_Cancel(TRUE);
                        return S_OK;
                    }
                }
                s->loading_ = true;
                s->notify_nav_state();
                return S_OK;
            });
        webview_->add_NavigationStarting(nav_start, &tok_nav_start_);
        nav_start->Release();

        auto *src_changed = new ComHandler2<
            ICoreWebView2SourceChangedEventHandler,
            ICoreWebView2 *,
            ICoreWebView2SourceChangedEventArgs *>(
            kIid_SourceChanged,
            [weak_self](ICoreWebView2 *sender, ICoreWebView2SourceChangedEventArgs *) -> HRESULT {
                auto s = weak_self.lock();
                if (!s || s->stopping_.load()) return S_OK;
                LPWSTR wuri = nullptr;
                if (SUCCEEDED(sender->get_Source(&wuri)) && wuri) {
                    std::string uri = wide_to_utf8(wuri);
                    CoTaskMemFree(wuri);
                    s->emit_url(uri);
                }
                s->notify_nav_state();
                return S_OK;
            });
        webview_->add_SourceChanged(src_changed, &tok_src_changed_);
        src_changed->Release();

        auto *hist_changed = new ComHandler2<
            ICoreWebView2HistoryChangedEventHandler,
            ICoreWebView2 *,
            IUnknown *>(
            kIid_HistoryChanged,
            [weak_self](ICoreWebView2 *, IUnknown *) -> HRESULT {
                auto s = weak_self.lock();
                if (s && !s->stopping_.load()) {
                    s->notify_nav_state();
                }
                return S_OK;
            });
        webview_->add_HistoryChanged(hist_changed, &tok_hist_changed_);
        hist_changed->Release();

        auto *nav_done = new ComHandler2<
            ICoreWebView2NavigationCompletedEventHandler,
            ICoreWebView2 *,
            ICoreWebView2NavigationCompletedEventArgs *>(
            kIid_NavCompleted,
            [weak_self](ICoreWebView2 *sender, ICoreWebView2NavigationCompletedEventArgs *) -> HRESULT {
                auto s = weak_self.lock();
                if (!s || s->stopping_.load()) return S_OK;
                s->loading_ = false;
                LPWSTR wuri = nullptr;
                if (SUCCEEDED(sender->get_Source(&wuri)) && wuri) {
                    std::string uri = wide_to_utf8(wuri);
                    CoTaskMemFree(wuri);
                    s->emit_url(uri);
                }
                s->notify_nav_state();
                return S_OK;
            });
        webview_->add_NavigationCompleted(nav_done, &tok_nav_done_);
        nav_done->Release();

        auto *title_changed = new ComHandler2<
            ICoreWebView2DocumentTitleChangedEventHandler,
            ICoreWebView2 *,
            IUnknown *>(
            kIid_TitleChanged,
            [weak_self](ICoreWebView2 *sender, IUnknown *) -> HRESULT {
                auto s = weak_self.lock();
                if (!s || s->stopping_.load()) return S_OK;
                LPWSTR wtitle = nullptr;
                if (SUCCEEDED(sender->get_DocumentTitle(&wtitle)) && wtitle) {
                    std::string title = wide_to_utf8(wtitle);
                    CoTaskMemFree(wtitle);
                    s->emit_title(title);
                }
                return S_OK;
            });
        webview_->add_DocumentTitleChanged(title_changed, &tok_title_changed_);
        title_changed->Release();

        auto *new_win = new ComHandler2<
            ICoreWebView2NewWindowRequestedEventHandler,
            ICoreWebView2 *,
            ICoreWebView2NewWindowRequestedEventArgs *>(
            kIid_NewWindow,
            [weak_self](ICoreWebView2 *sender, ICoreWebView2NewWindowRequestedEventArgs *args) -> HRESULT {
                auto s = weak_self.lock();
                if (!s || s->stopping_.load()) return S_OK;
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

        auto *web_msg = new ComHandler2<
            ICoreWebView2WebMessageReceivedEventHandler,
            ICoreWebView2 *,
            ICoreWebView2WebMessageReceivedEventArgs *>(
            kIid_WebMessage,
            [weak_self](ICoreWebView2 *, ICoreWebView2WebMessageReceivedEventArgs *args) -> HRESULT {
                auto s = weak_self.lock();
                if (!s || s->stopping_.load()) return S_OK;
                LPWSTR wmsg = nullptr;
                HRESULT hr = args->TryGetWebMessageAsString(&wmsg);
                if (FAILED(hr) || !wmsg) {
                    hr = args->get_WebMessageAsJson(&wmsg);
                }
                if (SUCCEEDED(hr) && wmsg) {
                    std::string msg = wide_to_utf8(wmsg);
                    CoTaskMemFree(wmsg);
                    s->emit_web_message(msg);
                }
                return S_OK;
            });
        webview_->add_WebMessageReceived(web_msg, &tok_web_msg_);
        web_msg->Release();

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
        if (!webview_ || stopping_.load()) return;
        BOOL can_back = FALSE;
        BOOL can_fwd = FALSE;
        webview_->get_CanGoBack(&can_back);
        webview_->get_CanGoForward(&can_fwd);
        emit_nav(can_back != FALSE, can_fwd != FALSE, loading_);
    }

    // Legacy PrintWindow fallback (used ONLY on older Win10 without borderless WGC)
    void create_capture_dib_on_ui(int width, int height) {
        destroy_capture_dib_on_ui();
        HDC screen_dc = GetDC(nullptr);
        mem_dc_ = CreateCompatibleDC(screen_dc);
        ReleaseDC(nullptr, screen_dc);

        BITMAPINFO bmi = {};
        bmi.bmiHeader.biSize = sizeof(BITMAPINFOHEADER);
        bmi.bmiHeader.biWidth = width;
        bmi.bmiHeader.biHeight = -height;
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

    void capture_frame_fallback_on_ui() {
        if (in_capture_ || in_sta_dispatch_ || stopping_.load()) return;
        HWND hwnd = hwnd_.load();
        if (!hwnd || !mem_dc_ || !dib_bits_ || !webview_ || dib_w_ <= 0 || dib_h_ <= 0) {
            return;
        }

        in_capture_ = true;
        BOOL ok = PrintWindow(hwnd, mem_dc_, kPwRenderFullContent);
        in_capture_ = false;
        if (!ok || stopping_.load()) {
            return;
        }

        const int w = dib_w_;
        const int h = dib_h_;
        const size_t pixel_count = static_cast<size_t>(w) * static_cast<size_t>(h);
        const size_t byte_count = pixel_count * 4u;

        if (has_prev_bgra_ && prev_bgra_.size() == byte_count &&
            std::memcmp(prev_bgra_.data(), dib_bits_, byte_count) == 0) {
            return;
        }

        prev_bgra_.resize(byte_count);
        std::memcpy(prev_bgra_.data(), dib_bits_, byte_count);
        has_prev_bgra_ = true;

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

        {
            std::lock_guard<std::mutex> lock(frame_mu_);
            latest_frame_.width = w;
            latest_frame_.height = h;
            latest_frame_.rgba.swap(ui_rgba_scratch_);
            frame_dirty_ = true;
        }
    }

    void cleanup_com_and_dib_on_ui() {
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
    std::atomic<int> target_w_{1280};
    std::atomic<int> target_h_{720};
    std::atomic<bool> wgc_active_{false};

    std::mutex cb_mu_;
    WebViewCallbacks callbacks_;
    CreateEnvWithOptionsFn create_env_fn_ = nullptr;

    std::atomic<bool> stopping_{false};
    std::atomic<HWND> hwnd_{nullptr};
    std::atomic<bool> wake_posted_{false};
    bool shutdown_started_ = false;
    bool in_capture_ = false;
    bool in_sta_dispatch_ = false;
    bool reentrant_wake_needed_ = false;

    std::mutex queue_mu_;
    std::deque<std::function<void(WebView2Session &)>> tasks_;
    bool has_coalesced_move_ = false;
    float coalesced_move_x_ = 0.0f;
    float coalesced_move_y_ = 0.0f;
    PointerButton coalesced_move_btn_ = PointerButton::None;
    bool has_coalesced_wheel_ = false;
    float coalesced_wheel_x_ = 0.0f;
    float coalesced_wheel_y_pos_ = 0.0f;
    float coalesced_wheel_delta_ = 0.0f;

    std::mutex log_mu_;
    std::vector<std::string> pending_errors_;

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

    HDC mem_dc_ = nullptr;
    HBITMAP dib_bitmap_ = nullptr;
    HGDIOBJ old_bitmap_ = nullptr;
    void *dib_bits_ = nullptr;
    int dib_w_ = 0;
    int dib_h_ = 0;
    std::vector<uint8_t> prev_bgra_;
    bool has_prev_bgra_ = false;
    std::vector<uint8_t> ui_rgba_scratch_;

    std::mutex frame_mu_;
    FrameBuffer latest_frame_;
    bool frame_dirty_ = false;
};

// ============================================================================
// WindowsWebView2Backend
// ============================================================================

class WindowsWebView2Backend final : public IWebViewBackend {
public:
    WindowsWebView2Backend() = default;
    ~WindowsWebView2Backend() override { dispose(); }

    bool initialize(int width, int height, const WebViewCallbacks &callbacks) override {
        dispose();

        CreateEnvWithOptionsFn create_env = get_create_env_fn();
        if (!create_env) {
            gd_log_error("GoxWebView (Win): failed to load WebView2Loader.dll.");
            return false;
        }

        int w = std::clamp(width, 64, 4096);
        int h = std::clamp(height, 64, 4096);
        session_ = std::make_shared<WebView2Session>(w, h, callbacks, create_env);
        session_->start_async();
        return true;
    }

    void resize(int width, int height) override {
        if (!session_) return;
        int w = std::clamp(width, 64, 4096);
        int h = std::clamp(height, 64, 4096);
        session_->enqueue_task([w, h](WebView2Session &s) { s.apply_resize_on_ui(w, h); });
    }

    void load_url(const std::string &url) override {
        if (!session_) return;
        session_->enqueue_task([url](WebView2Session &s) { s.navigate_on_ui(url); });
    }

    void go_back() override {
        if (!session_) return;
        session_->enqueue_task([](WebView2Session &s) { s.go_back_on_ui(); });
    }

    void go_forward() override {
        if (!session_) return;
        session_->enqueue_task([](WebView2Session &s) { s.go_forward_on_ui(); });
    }

    void reload() override {
        if (!session_) return;
        session_->enqueue_task([](WebView2Session &s) { s.reload_on_ui(); });
    }

    void eval_js(const std::string &script) override {
        if (!session_) return;
        session_->enqueue_task([script](WebView2Session &s) { s.eval_js_on_ui(script); });
    }

    void inject_pointer(PointerKind kind, float x, float y, PointerButton button, float wheel_y) override {
        if (!session_) return;
        session_->enqueue_pointer(kind, x, y, button, wheel_y);
    }

    void inject_key(int64_t keycode, int64_t unicode, bool pressed) override {
        if (!session_) return;
        session_->enqueue_task([keycode, unicode, pressed](WebView2Session &s) {
            s.apply_key_on_ui(keycode, unicode, pressed);
        });
    }

    bool poll_frame(FrameBuffer &out_frame) override {
        if (!session_) return false;
        return session_->poll_frame_and_logs(out_frame);
    }

    void dispose() override {
        if (session_) {
            session_->request_shutdown();
            session_.reset();
        }
    }

private:
    std::shared_ptr<WebView2Session> session_;
};

} // namespace

std::unique_ptr<IWebViewBackend> create_platform_webview_backend() {
    return std::make_unique<WindowsWebView2Backend>();
}

} // namespace gox

#endif // defined(_WIN32)
