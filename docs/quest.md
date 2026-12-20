# Meta Quest 一体机

Quest 直接运行 Android ARM64 应用，头显可独立加入房间或托管本地服务器。PC 桌面和 PCVR 仍使用 Windows 客户端及原来的 `bin/vrm-bridge.exe`。APK 安装后可以断开 USB，联机走头显自己的网络。

## 安装和联机

当前默认构建产物是用于侧载的调试签名包 `dist/GoXRealm-Quest.apk`，包名为 `com.cashewteam.goxrealm.quest.debug`（应用名 `GoXRealm Debug`），可与正式包 `com.cashewteam.goxrealm.quest`（应用名 `GoXRealm`）并存安装。在 Quest 开发者模式下允许 USB 调试，连接电脑后执行以下命令。连接了多台设备时，请在 `adb` 后加 `-s <设备序列号>`。

```powershell
$adb = Join-Path $env:ANDROID_HOME 'platform-tools\adb.exe'
& $adb devices -l
& $adb install -r .\dist\GoXRealm-Quest.apk
& $adb shell am start -W -a android.intent.action.MAIN -c android.intent.category.LAUNCHER -p com.cashewteam.goxrealm.quest.debug
```

以后可以在头显应用库的未知来源中启动 **GoXRealm Debug**（正式包为 **GoXRealm**）。验收时先从头显应用库冷启动一次，确认能直接看见主菜单。上面的命令通过普通启动器入口启动，和 Quest Home、OpenXR 一样应解析到 `com.godot.game.GodotApp`。

- **加入已有服务器**。进入「世界 → LAN 扫描」。同一局域网下，默认使用 UDP 25545 发现服务端。选择「收藏并连接」，或点「输入密码」后保存，再选择「进入房间」。
- **按地址加入**。点「世界 → + 添加」，用射线点击主机地址、端口或密码框，再用窗口下方的空间键盘输入。点「完成」收起键盘。地址填服务器的 IP 或域名。默认端口为 25545，服务器改过端口时以实际配置为准。其他设备上的服务器不能填成 `127.0.0.1`。
- **由 Quest 开服**。在「设置 → 本地内置服务端」配置密码和端口并保存，然后在「世界」页选择「启动本地服务器」。选择本地房间并进入。其他玩家可用 LAN 扫描或输入头显显示的局域网地址。托管期间保持应用在前台，退出应用会停止内置服务端。

主窗口和空间键盘下方各有一根白条。用射线对准白条，捏住拇指和食指或按住手柄扳机，拖到合适的位置再松开。键盘默认跟随主窗口。单独拖动键盘后，移动主窗口或切换输入框都会保留键盘的位置。重新定位主窗口可让键盘回到窗口下方。

裸手操作时，进房后像看手表一样抬起左腕，指尖朝右，视线对准左腕稍停一下。用右手射线对准「房内菜单」，捏合拇指与食指再松开即可展开。把左手转向前方、放下或移出视野即可收起未展开的小按钮。

手柄扳机用于点击。左手 Y 键在大厅重新定位主菜单，进房后可开关主菜单。左手菜单键展开腕表。在「设置」开启麦克风时才会请求 Android 录音权限。选择按键说话模式并开麦后按住左手 X 键发言。应用失去 XR 焦点时会停止采集。

连接服务器和读取角色时，视野上方会显示加载提示。进入模型世界后，进度条依次显示下载、解析贴图、构建碰撞和设置光照等阶段。模型解析的百分比按阶段估算。其他玩家的角色加载完毕后会替换临时占位模型。

## 透视与画质

大厅和默认世界自动使用系统透视，隐藏虚拟地板和网格，保留菜单、人物和碰撞。进入默认房间后，地面会显示座位圈、编号和方向箭头，退回大厅时收起。进入 XR 网格或 USD 世界时恢复虚拟背景，返回大厅后重新开启透视。运行时不支持透视时保留虚拟背景。

在「设置 → 视频设置」中可选择 70%、80%、90% 或原生 100% 的渲染分辨率，以及关闭抗锯齿、MSAA 2× 或 MSAA 4×。默认使用 100% 和 MSAA 4×，刷新率默认 72 Hz。可在「最高帧率」中选择 72、90 或 120 FPS，实际刷新率取决于头显支持的档位。修改立即生效并保存在头显上，升级保留已保存的档位。复杂场景掉帧时可以试用 MSAA 2×。

MSAA 主要平滑模型轮廓。主菜单和腕上展开面板使用 [OpenXR 合成层](https://docs.godotengine.org/en/stable/tutorials/xr/openxr_composition_layers.html)，分别以 1920 × 1200 和 780 × 1050 绘制。降低 3D 分辨率时，菜单和文字仍保持原有清晰度。不支持独立合成层时回退到 3D 面板。

Quest、PC 和 PCVR 共用[模型贴图加载逻辑](modules.md)。客户端在加载 VRM 人物和 GLB 世界时生成多级渐远纹理（mipmap），减少远处细纹的闪烁。贴图层级会增加加载时间和纹理内存占用，尤其是在同一房间加载多个高分辨率人物时。

100% 按 OpenXR 推荐的画面比例等比放大到单眼面板能容纳的最大尺寸。例如，Quest 2 的单眼面板为 1832 × 1920，推荐尺寸为 1440 × 1584 时，实际渲染为 1745 × 1920。读取不到面板尺寸时使用运行时推荐值。此设置只调整虚拟画面的分辨率，透视由系统合成。

## 从源码构建

在 Windows PowerShell 中从本仓库根目录运行。需要 Godot 4.8 标准版及同版导出模板、JDK 17、Android SDK 和 NDK、Go 和 `gomobile`、`gobind`。Godot 编辑器的 Android SDK 与 Java SDK 路径应指向本机安装目录。可参考 [Godot Android 导出说明](https://docs.godotengine.org/en/stable/tutorials/export/exporting_for_android.html) 和 [Android OpenXR 部署说明](https://docs.godotengine.org/en/stable/tutorials/xr/deploying_to_android.html)。

从 4.7 升级时，先在 Godot 4.8 中安装匹配的导出模板。若工作区保留了旧的 `android/build`，请将它和 `android/.build_version` 一起备份到项目外，再运行构建脚本。4.8 的启动 Activity 位于 `dataLib` 模块，不能沿用旧版 Gradle 工程。

请使用包含 `src/client/questbridge` 和 `scripts/build-android.ps1 -Quest` 的 `VRMLanServer` 仓库。本次验证使用 Go 1.27.4、NDK 28.2.13676358 和 SDK 平台 36。Go 版本需满足服务端的 `go.mod`。以下两个工具的版本与该模块中的 `golang.org/x/mobile` 一致，已装好时可跳过。

```powershell
go install golang.org/x/mobile/cmd/gomobile@v0.0.0-20261117202452-47699113848a
go install golang.org/x/mobile/cmd/gobind@v0.0.0-20261117202452-47699113848a
```

确保工具位于 `PATH` 中，设置 `ANDROID_HOME`，按需指定 `ANDROID_NDK_HOME`。首次构建需要下载 Go 模块和 Gradle 依赖。脚本还会用 `curl.exe` 下载 [Godot OpenXR Vendors 5.2.1](https://github.com/GodotVR/godot_openxr_vendors/releases/tag/5.2.1-stable)，校验 SHA-256 后缓存到 `.godot/quest/`，仅将 Meta 的 Android 插件打入 APK。

```powershell
$godot = 'E:\Program Files\Godot_v4.8-stable_win64.exe\Godot_v4.8-stable_win64_console.exe'
.\scripts\build-quest.ps1 -Godot $godot -ServerRoot ..\VRMLanServer -TestBridge
```

脚本调用 `VRMLanServer/scripts/build-android.ps1 -Quest`，将 Go 仓库生成的 `bin/android/questbridge.aar` 复制到本仓库的 `.godot/quest/`。随后脚本从 Godot 导出模板安装缺失的 `android/build`，注入 `quest/android/` 中的 Kotlin 插件和 Quest 启动配置，导出并检查 APK。已有配套 AAR 时可将它放到 `.godot/quest/questbridge.aar`，使用 `-SkipBridge` 跳过 Go 构建。

| 参数 | 用途 |
| --- | --- |
| `-Godot` | 指定 4.8 标准版的解压目录或控制台可执行文件。也可设置环境变量 `GODOT` |
| `-ServerRoot` | 指定服务端源码目录，默认是同级的 `VRMLanServer` |
| `-JavaHome` | 指定 JDK。默认优先采用 Godot 编辑器的 Android Java SDK 配置 |
| `-TestBridge` | 在开发机上启动临时服务端和桌面客户端，验证 XR 玩家身份、加密进房、聊天与位姿传输 |
| `-SkipBridge` | 只改了 Godot 或 Kotlin 代码时复用本机的 `.godot/quest/questbridge.aar`。Go 代码或服务端版本改变后应重建 |
| `-Release` | 使用正式签名和 Release 版 OpenXR 插件，输出 `dist/GoXRealm-Quest-release.apk`。省略时仍然构建调试包 |

### 正式签名

构建前请在本机或 CI 的密钥管理工具中配置 [Godot Android 导出变量](https://docs.godotengine.org/en/stable/tutorials/export/exporting_for_android.html)。`GODOT_ANDROID_KEYSTORE_RELEASE_PATH` 指向密钥库文件，`GODOT_ANDROID_KEYSTORE_RELEASE_USER` 是密钥别名，`GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD` 是密钥库和私钥共用的密码。密钥库和密码均应保存在仓库外。

如果本机已安装 PowerShell 命令 `Invoke-AndroidReleaseBuild`，脚本在没有设置密码环境变量时会通过该命令临时加载签名配置。构建完成后会检查签名、启动入口和必要的原生库。

```powershell
.\scripts\build-quest.ps1 -Godot $godot -Release
```

正式包（`com.cashewteam.goxrealm.quest`）和调试包（`com.cashewteam.goxrealm.quest.debug`）使用不同包名，可同时安装在头显上且数据相互独立。正式包后续更新仍需继续使用同一份正式签名，签名证书不同时 Android 会拒绝覆盖安装。

## 实现边界

- 只有 `Meta Quest` / `Meta Quest Debug` 导出预设带有 `quest` 特性。它使用 OpenXR、OpenGL ES Compatibility 和 ARM64。PC 的渲染设置与 OpenXR 重启流程保持独立。
- `BridgeClient` 在 Quest 上选择 `AndroidAarTransport`。Kotlin 插件调用进程内的 Go `Start` 和 `Stop`，复用现有带随机令牌的本机 HTTP 与 WebSocket 接口。桥接器仅监听 `127.0.0.1` 随机端口。供其他玩家加入的端口由内置服务端单独管理。
- Go 入口和跨端联机测试位于 `VRMLanServer/src/client/questbridge/`。共用桥接器在 Quest 模式下使用应用私有缓存路径，并在先建立社交连接再加入房间时保持 XR 玩家身份。可在 Go 仓库中单独运行 `.\scripts\build-android.ps1 -Quest -TestBridge`。
- 角色配置、内置 VRM 和缓存保存在 Android 应用私有目录。覆盖安装时保留原有数据。Quest 不显示桌面窗口和 Bot 配置项。本次范围不含 Meta 空间扫描或商店发布。

## 排查与验证

头显必须与主机网络互通。广播发现受访客网络、接入点隔离或防火墙影响时，可先手动填入服务器地址。使用非默认端口的服务器也请直接添加。启动异常时可检查当前应用的日志。

```powershell
# 调试包为 com.cashewteam.goxrealm.quest.debug，正式包为 com.cashewteam.goxrealm.quest
$appPid = & $adb shell pidof com.cashewteam.goxrealm.quest.debug
& $adb logcat -d "--pid=$appPid" | Select-String '\[Quest\]|SCRIPT ERROR|AndroidRuntime|OpenXR'
```

正常启动时应能看到 `[Quest] OpenXR ready` 和 `[Quest] In-process bridge ready`。验收时可分别用 Quest 和 PC 托管带密码的双人房间，确认对方能扫描发现、加入、看到彼此移动、离房并再次加入。
