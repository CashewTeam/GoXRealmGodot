# goxrealm_webview (Godot 4.8 Native WebView GDExtension)

Cross-platform offscreen native WebView GDExtension for GoXRealm (`VRMLanGodot`), targeting:

- **Windows (`x86_64`)**: Microsoft Edge WebView2 (`ICoreWebView2CompositionController` + DirectComposition + non-blocking `WebView2Session` STA thread + dedicated `Windows.Graphics.Capture` `Direct3D11CaptureFramePool::CreateFreeThreaded` GPU capture worker thread with automatic `PrintWindow` fallback on legacy systems + 1000Hz+ pointer move/wheel coalescing) rendering to a Godot `ImageTexture` (`RGBA8`) shared by both Windows Desktop and Windows OpenXR (`OpenXRCompositionLayerQuad`).
- **macOS (`arm64` + `x86_64` universal)**: Apple `WKWebView` (`WKUserContentController` + `takeSnapshotWithConfiguration` + synthetic `NSEvent` pointer/scroll/keyboard injection).

Uses Godot 4.8's C GDExtension interface (`third_party/godot_api/gdextension_interface.h`) directly with zero external runtime dependencies.

## GDScript Contract (`GoxWebView : RefCounted`)

Instantiate via `ClassDB.instantiate("GoxWebView")`.

### Methods
- `initialize(width: int, height: int) -> bool`
- `resize(width: int, height: int)`
- `load_url(url: String)` *(allows `http://`, `https://`, `about:blank`; blocks custom schemes like `bilibili://`, `intent://`)*
- `go_back()`
- `go_forward()`
- `reload()`
- `eval_js(script: String)`
- `inject_pointer(kind: int, x: float, y: float, button: int, wheel_y: float)`
  - `kind`: `0=MOVE`, `1=DOWN`, `2=UP`, `3=WHEEL`
  - `button`: `0=NONE`, `1=LEFT`, `2=RIGHT`, `3=MIDDLE`
  - `x, y`: top-left pixel coordinates; `wheel_y`: positive = up, negative = down (notches)
- `inject_scroll(x: float, y: float, dx: float, dy: float)` (macOS) forwards two-axis trackpad movement in pixels, positive right/down.
- `inject_key(keycode: int, unicode: int, pressed: bool)`
- `poll_frame() -> bool` *(uploads dirty RGBA8 frame to `ImageTexture` and flushes signals on main thread)*
- `get_texture() -> ImageTexture`
- `dispose()`

### Signals
- `url_changed(url: String)`
- `title_changed(title: String)`
- `nav_state_changed(can_back: bool, can_fwd: bool, loading: bool)`
- `web_message_received(payload: String)`
  - Windows JS bridge: `window.chrome.webview.postMessage(payload)`
  - macOS JS bridge: `window.webkit.messageHandlers.goxrealm.postMessage(payload)`

## Building

### Windows (`x86_64`)
Supports both MSYS2 UCRT64 (`g++` + Ninja, zero external CRT DLLs) and MSVC 2022 (`cmake -A x64`).

```powershell
cd E:\github\VRMLanGodot\native\goxrealm_webview
.\build_windows.ps1 -Config Both
```

Outputs deployed to `addons/goxrealm_webview/bin/`:
- `goxrealm_webview.windows.release.x86_64.dll`
- `goxrealm_webview.windows.debug.x86_64.dll`
- `WebView2Loader.dll`

### macOS (`arm64` + `x86_64` Universal)
Requires Xcode Command Line Tools on macOS. The macOS packaging script builds both configurations automatically.

```bash
cd native/goxrealm_webview
./build_macos.sh Both
```

Outputs deployed to `addons/goxrealm_webview/bin/`:
- `libgoxrealm_webview.macos.release.universal.dylib`
- `libgoxrealm_webview.macos.debug.universal.dylib`

## Upgrading Godot ABI Header
To regenerate `third_party/godot_api/gdextension_interface.h` for a newer Godot version:

```powershell
cd third_party/godot_api
Godot_v4.8-stable_win64_console.exe --headless --dump-gdextension-interface
```
