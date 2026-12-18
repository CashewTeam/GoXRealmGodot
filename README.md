# GoXRealm（Godot 桌面端 / PCVR / Meta Quest / AI Bot 客户端）

**GoXRealm** 是基于 Godot 4.8 和 Jolt Physics 3D 的多人联机客户端。桌面端和 PCVR 使用 Forward Plus 与独立的 Go Sidecar。Meta Quest 一体机使用 OpenXR、OpenGL ES 和 APK 内的 Go 桥接库。

同一套客户端支持 **PC 键鼠桌面游玩**、**PC OpenXR（PCVR）**、**Quest 独立运行** 以及 **AI Bot / MCP 托管模式**，可与 **PICO OS 6 头显** 和其他 PC 好友在同一局域网或自建房间内实时共处。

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
- **3D 空间语音**：16 kHz 单声道实时采集，支持自由麦（VAD 可调阈值）、按键说话（`V`）、静音与自听回环；远端好友声音绑定在其 3D 头部位置随距离与方位衰减，并实时驱动口型与头顶绿点指示。
- **轻量化 HUD 与视频设置**：默认隐藏菜单不遮挡画面；按 `ESC` 展开快捷与管理菜单，内置独立 **视频设置面板**（渲染缩放 `50%~200%`、多种抗锯齿、各向异性过滤、全屏/无边窗口/自由窗口及分辨率预设）。

### 6. AI Bot / MCP 托管模式
- 通过设置页开关或 CLI 参数 `-- --bot` 启动独立 AI Bot 窗口（配置文件与普通模式隔离，支持同机双开）。
- 暴露本地 REST / WebSocket 与 **14 工具 Streamable HTTP MCP Server**（`http://127.0.0.1:25600/mcp`），支持 2.5D A\* 空间寻路、离屏纯净 3D 视角抓拍、一键下载并运行 Sherpa-ONNX 双语流式语音识别（ASR）、局内一键「人工接管」与低功耗节能渲染。

---

## 快速开始

### macOS 桌面版

支持 macOS 13 及以上。Apple Silicon 和 Intel 共用一个应用包，运行时无需另装 Go 或 Godot。

构建时安装 Godot 4.8-stable 和对应的 macOS 导出模板、Go 1.27.3 以及 Xcode Command Line Tools。将 `VRMLanServer` 与本仓库放在同一父目录，在本仓库根目录执行

```bash
./scripts/build-macos.sh
open dist/GoXRealm.app
```

脚本会编译双架构的 `bin/vrm-bridge` 供编辑器使用，将它放入应用的 `Contents/MacOS`，并生成 `dist/GoXRealm-macOS.zip`。单独使用 Godot 的「导出」不会打包 Go 程序。可用环境变量 `VRMLAN_SERVER_DIR` 指定 Go 仓库路径，`GODOT` 指定 Godot 可执行文件路径。

默认使用本机临时签名（ad hoc）。ZIP 根目录附有[首次打开说明.txt](scripts/首次打开说明.txt)，供下载后首次启动受阻的用户查阅。公开分发前需另做 Developer ID 签名和 Apple 公证。局域网发现和语音聊天分别需要本地网络和麦克风权限。

验证本机开房、聊天、内置角色上传和进程退出可运行

```bash
/Applications/Godot.app/Contents/MacOS/Godot --headless --path . --script tests/test_sidecar_e2e.gd
```

完整测试中的外部模型、动作和世界样本位于 `VRMLanServer/assets/{VRM,VRMA,USD}`，需自行准备。打包无需这些样本。

### Meta Quest 一体机

将 Quest 调试 APK 安装到头显后，进入「世界」页，使用「LAN 扫描」或「+ 添加」连接服务器，也可以直接「启动本地服务器」。运行时无需 PC、Link 或外部 `vrm-bridge.exe`。

在 Windows 上运行 `.\scripts\build-quest.ps1 -Godot <Godot控制台路径> -TestBridge` 可生成 `dist/GoXRealm-Quest.apk`。构建依赖、安装命令和真机验证步骤见 [Quest 开发与联机说明](docs/quest.md)。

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
