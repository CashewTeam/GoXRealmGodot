# GoXRealm（Godot 桌面端 / PCVR / Meta Quest / AI Bot 客户端）

**GoXRealm** 是基于 Godot 4.8 和 Jolt Physics 3D 的多人联机客户端。桌面端和 PCVR 使用 Forward Plus 与独立的 Go Sidecar。Meta Quest 一体机使用 OpenXR、OpenGL ES 和 APK 内的 Go 桥接库。

同一套客户端支持 **Windows 和 macOS 桌面游玩**、**PC OpenXR（PCVR）**、**Quest 独立运行** 以及 **AI Bot / MCP 托管模式**，可与 **PICO OS 6 头显** 和其他 PC 好友在同一局域网或自建房间内实时共处。

## 下载与首次启动

| 平台 | 版本 | 下载安装包 |
| --- | --- | --- |
| macOS 13 及以上 · Apple Silicon / Intel | v1.1.1 | [下载 macOS ZIP](https://github.com/CashewTeam/GoXRealmGodot/releases/download/v1.1.1/GoXRealm-Godot-v1.1.1-macos-universal.zip) |
| Meta Quest 一体机 | v1.1.1 | [下载 Quest 正式签名 APK](https://github.com/CashewTeam/GoXRealmGodot/releases/download/v1.1.1/GoXRealm-v1.1.1-quest-arm64.apk) |
| Windows x64 · 桌面 / PCVR | v1.1.1 | [下载 Windows ZIP](https://github.com/CashewTeam/GoXRealmGodot/releases/download/v1.1.1/GoXRealm-Godot-v1.1.1-windows-amd64.zip) |

三个安装包共用 [1.1.1 发布页](https://github.com/CashewTeam/GoXRealmGodot/releases/tag/v1.1.1)，可在页面底部核对 SHA-256。使用安装包无需另装 Godot 或 Go。

### macOS

1. 解压 ZIP，把 `GoXRealm.app` 拖到「应用程序」文件夹，保留原文件名，双击打开。
2. 如果 macOS 提示无法验证开发者，请先确认下载来源可信。本版采用临时签名（ad hoc），未经 Apple 公证。可在「系统设置 → 隐私与安全」中选择[仍要打开](https://support.apple.com/zh-cn/guide/mac-help/mh40616/mac)，或按下面的说明操作。若系统提示检测到恶意软件，请停止操作。
3. 使用「LAN 扫描」时允许访问本地网络，需要语音聊天时允许访问麦克风。

<details>
<summary>首次打开受阻时，如何使用终端处理？</summary>

确认应用位于「应用程序」文件夹后，按 `Command + 空格` 搜索并打开「终端」，粘贴下面一行并按回车。

```bash
xattr -dr com.apple.quarantine "/Applications/GoXRealm.app"
```

这条命令只移除该应用及其内部文件的下载隔离标记。执行一次后，回到「应用程序」双击打开即可。能正常打开时无需执行。ZIP 内也附有[首次打开说明.txt](scripts/首次打开说明.txt)。

</details>

### Meta Quest

1. 开启头显的开发者模式，用 USB 数据线连接电脑，在头显内允许这台电脑进行 USB 调试。
2. 用 SideQuest 安装下载的 APK，或在电脑上打开终端，进入 APK 所在目录后运行 `adb install -r GoXRealm-Quest-release.apk`。
3. 安装完成后可断开 USB，在头显的「应用库 → 未知来源」中打开 **GoXRealm**。运行时无需 PC 或 Link。若看不到主菜单，按左手柄 `Y` 键重新定位。

> **从调试版切换到正式版**　若提示签名冲突，请先备份数据，再卸载调试版并安装正式版。卸载会清除应用本地数据。

### Windows

完整解压 ZIP，保留 `bin/vrm-bridge.exe`，双击 `VRMLanGodot.exe` 启动。

### 第一次联机

在「世界」页选择「启动本地服务器」开房。同一局域网的好友可用「LAN 扫描」加入，也可点「+ 添加」输入服务器地址和端口（默认 `25545`）。

---

## 核心功能亮点

### 1. 多人世界大厅、好友私信与一键内置开服
- **四分页现代主菜单**：顶部整合 `世界 / 角色 / 社交 / 设置` 四大分页，支持多服务器同时在线、收藏服务器并发测速、同端口 UDP 局域网自动发现与房间封面卡片展示。
- **社交与私信**：支持好友管理、在线状态追踪、房间公聊与 1v1 本地持久化私信。
- **头显 / PC 零部署开房**：在「设置 → 本地内置服务端」或大厅卡片内一键启动进程内 Go 服务端并直接加入本机，房主自动拥有管理员权限，且直接共享本地明文模型库。

### 2. VRM 0.x / 1.0 虚拟形象与三层动作融合
- **路径直引式本地模型库**：直接按源路径登记 `.vrm` 文件（不重复拷贝大文件），支持多角色档案快切与端到端加密自动同步。
- **高质量 MToon 渲染与物理**：采用 `godot-vrm` + `Godot-MToon-Shader`（搭配 `FILMIC` 色调映射抑制高光过曝），支持 SpringBone 动态骨骼与多网格表情形态键修复；模型加载期间自动以轻量火柴人占位。
- **三层骨骼动作融合**：
  - **底层动作**：支持导入并播放 `.vrma` 骨骼动画（播放/暂停/循环/变速/进度拖动）；未播放 VRMA 时自动运行 10 状态全身状态机（站/走/跑/跳/蹲/趴）与 4 套手型平滑切换。
  - **外部 VMC 动捕**：支持叠加本地 UDP VMC 动捕信号（上半身叠加或全身接管），断流后平滑回退。
  - **表情与口型**：叠加自动眨眼、语音 RMS 实时口型同步、手动表情调试及 Bot 定时表情混合。

### 3. 三种空间世界与 Jolt 物理碰撞
- **默认座位空间**：支持 `Round`（圆环围坐）与 `Side by side`（并排）布局，地面显示空座导引，支持点击换座与一键回座。
- **XR 实时扫描空间**：实时接收 PICO 端扫描上传的 3D 语义房间网格（25 类语义着色、门窗半透明、聚类 3D 尺寸标签与线框切换），并生成 Jolt 物理碰撞体与防穿模规则（支持 `Y0 / -Y` 地面、楼梯安全区，同时允许穿门/穿窗）。
- **USD / `.glb` 3D 虚拟世界**：支持加入服务端托管的 USD 世界房间，自动下载解密并挂载 `.glb` 场景、应用服务端配置的原点旋转矫正与可行走碰撞，配合远景视距裁切优化呈现大场景空间。

### 4. PC OpenXR（PCVR）支持
- 启动时可开启 OpenXR 模式，在 PCVR 下提供独立 OpenXR Rig、手柄 3D 模型、双臂/头身 IK、左手腕抬腕 UI 面板、射线交互指针与平滑移动/瞬移反馈。

### 5. 3D 空间语音、沉浸 HUD 与独立画质设置
- **多人传输** 使用联机协议 v2，服务器、PICO、Godot 桌面端和 Quest 需要同步升级。骨骼和表情按关键帧增量同步，位置根据移动速度调整频率，语音使用 24 kbps Opus。Windows 升级时请同时更新安装目录内的 `bin/vrm-bridge.exe`，Quest 的网络库已包含在 APK 中。
- **3D 空间语音**：16 kHz 单声道实时采集，支持自由麦（VAD 可调阈值）、按键说话（`V`）、静音与自听回环；远端好友声音绑定在其 3D 头部位置随距离与方位衰减，并实时驱动口型与头顶绿点指示。
- **轻量化 HUD 与视频设置**：默认隐藏菜单不遮挡画面；按 `ESC` 展开快捷与管理菜单，内置独立 **视频设置面板**（渲染缩放 `50%~200%`、多种抗锯齿、各向异性过滤、全屏/无边窗口/自由窗口及分辨率预设）。

**macOS 空间浏览器**　双指滑动可横向或纵向滚动网页。指向窗口底部的白条时，双指上下滑动可将窗口推远或拉近，无需按住白条。在浏览器上双指捏合或张开，可围绕指向的位置缩放整个面板，网页分辨率保持不变。鼠标被游戏捕获时，用屏幕中心的准星瞄准。

### 6. AI Bot / MCP 托管模式
- 通过设置页开关或 CLI 参数 `-- --bot` 启动独立 AI Bot 窗口（配置文件与普通模式隔离，支持同机双开）。
- 暴露本地 REST / WebSocket 与 **14 工具 Streamable HTTP MCP Server**（`http://127.0.0.1:25600/mcp`），支持 2.5D A\* 空间寻路、离屏纯净 3D 视角抓拍、一键下载并运行 Sherpa-ONNX 双语流式语音识别（ASR）、局内一键「人工接管」与低功耗节能渲染。

---

## 离线名称审核

昵称、房间名和世界名由共享 Go 模块在本机预检，服务端会再次校验并应用该服的黑白名单。若昵称被服务器拒绝，请在设置中修改昵称后重新连接。审核无需云服务。

## 从源码构建与运行

### 手动发布 GitHub Release

将 [发布工作流](.github/workflows/release.yml) 推送到默认分支后，在 **Actions → Release Godot → Run workflow** 选择可信分支和至少一个平台。推送代码和标签不会启动发布。

- `Release tag` 留空时仅构建，在运行页下载 Artifacts。填写新标签（如 `v1.2.0`）后，所有选中平台构建成功时自动发布正式 Release，附带 SHA256SUMS.txt。已有标签不会被覆盖。
- `server_ref` 指定 [GoXRealm](https://github.com/CashewTeam/GoXRealm) 的分支、标签或提交 SHA。默认使用 `main`，所有平台使用同一次解析的提交。建议先推送配套的服务端改动，正式发布时填入该提交 SHA。私有仓库需添加仅具有该仓库 Contents 读取权限的 `SERVER_READ_TOKEN`。
- Windows x64、macOS 通用版和 Quest ARM64 默认全选，可单独勾选。Windows 包含 WebView2 加载器和 Go 桥接程序，macOS 沿用本地临时签名，未经 Apple 公证。取消勾选 Quest 可跳过签名配置。
- 在 **Settings → Secrets and variables → Actions** 配置下列仓库机密。Quest 开启时缺少任一签名项都会停止发布。只在可信代码上运行签名流程。

| Secret | 内容 |
| --- | --- |
| `SIGN_KEYSTORE_BASE64` | Quest 原正式签名 JKS 的 Base64 文本，保留原签名才能覆盖升级 |
| `KEYSTORE_PASSWORD` | 密钥库密码 |
| `KEY_ALIAS` | 密钥别名 |
| `KEY_PASSWORD` | 私钥密码，即使与密钥库密码相同也需填写 |

可用 PowerShell 将密钥库编码到剪贴板，不要将密钥库或编码内容提交到 Git。

```powershell
[Convert]::ToBase64String([IO.File]::ReadAllBytes("C:\secure\release.keystore")) | Set-Clipboard
```

Quest 的 `versionName` 取标签去掉开头的 v，未填标签时使用 `build-运行序号`。`quest_version_code` 留空时取本工作流的运行序号加 4，手动指定时须高于已分发版本。该值只修改 CI 副本。

### 公共服务器和公告

开启 TUN 时，客户端优先按系统 DNS 连接。若连接失败，且服务器域名的 IPv4 解析结果均在 Fake-IP 网段 `198.18.0.0/15` 内，客户端会通过 HTTPS 向 Google Public DNS 查询该域名，查询失败时尝试 Cloudflare。查询不含端口、密码或下载路径。连接和资源下载共用成功的公网 IPv4，按 DNS 有效期缓存，最长 5 分钟。服务器标识、HTTP Host 和 TLS 校验仍使用原域名。

Windows、macOS 和 Quest 正式包共用 Godot 仓库的 Actions Secret `PUBLIC_SERVERS_JSON`。粘贴与 PICO 端相同的完整 JSON 数组即可，单独构建桌面版也会读这个配置。留空或填 `[]` 时不预置服务器。更改后需重新构建对应平台的安装包。构建所选的 `server_ref` 必须包含支持 `-public-servers`、`StartWithProfile` 和公共服域名的 Go 桥接库。

```json
[
  {"name":"公共一服","ip":"203.0.113.10","port":25545,"password":""},
  {"name":"公共二服","ip":"203.0.113.11","port":25545,"password":"示例连接密码"}
]
```

字段 `ip` 可填写 IPv4、IPv6 或域名（如 `play.example.com`），请勿填写协议前缀、路径或端口。无密码时保留空字符串，端口填数字。启动时默认自动连接。可在设置的服务器列表中逐台关闭自动连接，本机记住选择。关闭后停止重试，已建立的连接保持在线，仍可手动断开或重连。手动断开在本次运行中生效，同地址的个人配置优先。公共配置不会写入个人收藏。安装包内的连接密码可被提取，请勿使用管理员密码或复用其他账号密码。

本地构建时可设置同名环境变量 `PUBLIC_SERVERS_JSON`。打包脚本使用 Go 生成随机密钥，以 AES-256-GCM 加密配置。Windows 和 macOS 将密文编入 `vrm-bridge`，Quest 将密文编入 APK。客户端启动时在内存中解密。密钥随客户端分发，仍需使用独立的公共连接密码。桌面 Bot 模式不加载预置服务器。

桌面构建的 `server_ref` 必须包含支持 `serverListKey` 和 `serverListData` 的新版桥接程序。本地 macOS 构建如需预置服务器，请安装 PowerShell 7（`pwsh`）用于校验配置。覆盖升级旧版 Windows 客户端时，请移除旧的 `bin/public_servers.json`，新版不会读取该文件。

Quest 和 Windows Debug 共用 [局域网配置](quest/android/public_servers.debug.json)，默认连接 `192.168.2.132:25545`，密码为空。修改后需重新打包。Windows 执行 `./scripts/build-windows-debug.ps1 -Godot <Godot控制台路径>`，打开 `dist/GoXRealm-Debug/GoXRealm-Debug.exe`。

在「世界」或「设置 → 服务器连接管理」查看公共服的连接状态、断开或重新连接。已连接服务器的公告在菜单顶栏每 6 秒轮换，可在标题按钮上左右滑动，点击标题查看正文。

### macOS 桌面版

构建时安装 Godot 4.8-stable 和对应的 macOS 导出模板、Go 1.27.3 以及 Xcode Command Line Tools。将 `VRMLanServer` 与本仓库放在同一父目录，在本仓库根目录执行

```bash
./scripts/build-macos.sh
open dist/GoXRealm.app
```

脚本会编译 Apple Silicon 和 Intel 双架构的 `bin/vrm-bridge` 与 WKWebView 浏览器插件，将两者打入应用，并生成 `dist/GoXRealm-macOS.zip`。单独使用 Godot 的「导出」不会打包 Go 程序。可用环境变量 `VRMLAN_SERVER_DIR` 指定 Go 仓库路径，`GODOT` 指定 Godot 可执行文件路径。

macOS 使用 Metal 和 Forward+ 时，只有启用 TAA 才会编译相应的着色器。切换时会显示循环进度条，首帧渲染完成后自动消失。如果上次保存的抗锯齿模式是 TAA，启动时会沿用该设置。

若在 Godot 编辑器中调试浏览器或 TAA 进度条，首次打开项目或修改插件源码后，请先运行 `./native/goxrealm_webview/build_macos.sh Debug`，然后重新打开项目。

在 macOS 图形会话中运行以下测试，可验证网页纹理、输入焦点、键盘、嵌套滚动和重复开关。测试使用本地页面，无需联网。

```bash
/Applications/Godot.app/Contents/MacOS/Godot --path . --script tests/test_macos_webview.gd
```

脚本默认使用临时签名（ad hoc），并将首次打开说明放在 ZIP 根目录。如需通过 Apple 公证，请使用 Developer ID 签名并提交公证。

验证本机开房、聊天、内置角色上传和进程退出可运行

```bash
/Applications/Godot.app/Contents/MacOS/Godot --headless --path . --script tests/test_sidecar_e2e.gd
```

完整测试中的外部模型、动作和世界样本位于 `VRMLanServer/assets/{VRM,VRMA,USD}`，需自行准备。打包无需这些样本。

### Meta Quest 一体机

在 Windows 上运行 `.\scripts\build-quest.ps1 -Godot <Godot控制台路径> -TestBridge` 可生成调试包 `dist/GoXRealm-Quest.apk`。配置正式签名后加上 `-Release` 可生成 `dist/GoXRealm-Quest-release.apk`。构建依赖、签名配置和真机验证步骤见 [Quest 开发与联机说明](docs/quest.md)。

### PC 环境要求
- **Godot 4.8-stable**（`Forward Plus`）
- **Go `1.24+`**（仅在需要重新编译更新 `bin/vrm-bridge.exe` 时需要；仓库已随附配套二进制）

### PC 启动方式

```powershell
# 1. 启动普通桌面客户端
& "E:\Program Files\Godot_v4.8-stable_win64.exe\Godot_v4.8-stable_win64.exe" --path "E:\github\VRMLanGodot"

# 2. 启动独立 AI Bot 托管模式（支持与普通客户端同机双开）
& "E:\Program Files\Godot_v4.8-stable_win64.exe\Godot_v4.8-stable_win64.exe" --path "E:\github\VRMLanGodot" -- `
  --bot --server "127.0.0.1:25545" --room 0
```

如需从 `VRMLanServer` 仓库更新 `bin/vrm-bridge.exe`，在服务端仓库执行 `.\scripts\build-bridge.ps1` 即可自动编译并同步。

---

## 常用局内快捷键

| 按键 / 操作 | 功能 |
| :--- | :--- |
| `W` `A` `S` `D` / 方向键 | 移动 |
| `Shift` / `Space` | 疾跑 / 跳跃 |
| `C` / `Z` | 切换蹲伏 / 切换趴姿 |
| `R` | 重置回到当前座位坐标与正面视角 |
| `F5` | 切换第一人称 / 第三人称视角（自动保存） |
| `T` | 打开左下角聊天输入框（`Enter` 发送，`ESC` 取消） |
| `Tab` | 查看当前房间在线玩家列表 |
| `ESC` | 切换视角操控态与管理/视频设置菜单 |
| 左键点击画面 / 滚轮 | 锁定鼠标进入视角操控 / 第三人称缩放视距 |
| 按住 `V` | 按键说话模式（PTT）下发言 |

---

## 进阶文档

如需了解 Godot 前端与 Go Sidecar 的协作架构、CLI 参数与配置文件隔离、OpenXR / Bot / USD 世界模块实现细节及 21 组无头测试套件，请查阅 `docs/` 目录：

- **[系统架构与开发指南 (`docs/architecture.md`)](docs/architecture.md)**：总体架构图、Sidecar 通信边界、CLI 参数与配置目录说明、完整目录树与无头测试运行方法。
- **[功能模块详细说明 (`docs/modules.md`)](docs/modules.md)**：按 8 大功能域拆解大厅/社交、VRM/VRMA/VMC 动作管线、XR/USD 世界与碰撞、PC OpenXR、3D 语音、AI Bot/MCP/ASR 及 21 组测试覆盖清单。
