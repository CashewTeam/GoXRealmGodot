# GoXRealm (VRMLanGodot)

面向 **VRMLanServer** 的跨平台 **Godot 4.7.2** 原生 3D 联机桌面与 AI Bot 客户端（`Forward Plus` + `Jolt Physics 3D` + `godot-vrm` + `Godot-MToon-Shader`）。

通过无头纯 Go Sidecar（`bin/vrm-bridge.exe`，`CGO_ENABLED=0`）直接复用 `VRMLanServer` 的 `src/client/core`、内置服务端、X25519 + AES-256-GCM 端到端加密、v2 收敛 VRM 缓存与 AI Bot / MCP / ASR 网关，实现“零证书开箱直连、多档案模型库、VRM 0.x/1.0 与 `.vrma` 动画、25Hz VMC/OSC 同步、XR 空间网格碰撞、3D 空间语音、独立视频设置与 AI Bot 模式”完整桌面体验。

---

## 系统架构

```mermaid
flowchart LR
    subgraph GodotFrontend["VRMLanGodot (Godot 4.7.2 · Forward Plus + Jolt)"]
        UI["LobbyView / BotSettingsModal\nInWorldHud / VideoSettingsPanel"]
        AVATAR["VrmLoader + VrmAvatarController\nCharacterAnimator + VrmaPlayer + OscVmcCodec"]
        WORLD["WorldController + SeatingMath\nXrMeshWorld (Jolt 碰撞) + OverheadHud3D"]
        AUDIO["VoiceEngine\n(16kHz PCM16 采集 + AudioStreamPlayer3D)"]
        BOT["AI Bot 子系统\nBotController + BotPathfinder + VisionCapture"]
        TRANS["BridgeClient + GoSidecarTransport"]
    end

    subgraph GoSidecar["bin/vrm-bridge(.exe) · 纯 Go 无头 Sidecar"]
        BR["HTTP/WS Bridge (/bridge/* · X-Bridge-Token · stdin EOF 防僵尸)"]
        CORE["src/client/core + embedded_server.go\n(端到端加密 · 收敛缓存 · 局域网发现 · 内置服)"]
        BGW["Bot 自动化网关 (默认 127.0.0.1:25600)\nREST + WS + 14 个 MCP 工具 + Sherpa-ONNX 流式 ASR"]
    end

    UI --> TRANS
    AVATAR --> TRANS
    WORLD --> TRANS
    AUDIO --> TRANS
    BOT --> TRANS
    TRANS <-->|"127.0.0.1 HTTP + WebSocket (threaded 1MB chunks)"| BR
    BR --> CORE
    BR --> BGW
    CORE <-->|"单端口 :25545 (HTTP + WS + UDP LAN)"| SRV["VRMLanServer"]
```

---

## 核心功能

### 1. 多人游戏大厅、档案与模型库（`LobbyView.gd`、`BotSettingsModal.gd`）
- **类 Minecraft 暗黑大厅材质**（`UiTheme.gd`，支持 Windows/macOS HiDPI 自动缩放）。
- **多玩家档案管理**：支持多角色档快切与增删改（名称、UUIDv4 复制、绑定默认 VRM 头像）。
- **路径直引式 VRM 模型库**：通过原生多选文件对话框按源路径登记 `.vrm`（绝不向仓库/磁盘复制多份大模型；支持重命名、重定位与移除）。
- **服务器发现与内置开服**：收藏服务器列表并发 Ping 测速与人数/密码状态展示、同端口 UDP 局域网世界自动发现、进程内一键 **「启动内置服」** / **「加入本机」**（内置服务端房主自动获得管理员权限，且直接索引客户端本地明文模型库）。
- **Bot 与 MCP 设置弹窗**：可视化配置 Bot 开关、独立网关地址与 `Bearer Token`、UDP VMC 透传开关/混合模式、本地输出静音、低功耗渲染、Sherpa-ONNX 离线流式 ASR 开关与「一键复制 MCP 配置 JSON」。

### 2. VRM 0.x / 1.0 渲染与三层动作融合（`src/avatar/`）
- **运行时字节流加载（`VrmLoader.gd`）**：基于 `godot-vrm`（`VRMDocumentExtension`）从内存字节流动态实例化 VRM 0.x / 1.0（支持 `VRMC_node_constraint`、SpringBone 动态骨瞬移重置、多子网格面部形态键修复），无模型期间自动以轻量 **`StickmanAvatar.gd`** 火柴人替身占位。
- **MToon 色调映射优化**：采用 `TONE_MAPPER_FILMIC` 修复 MToon 材质在高光/强光照下的亮部过曝问题。
- **三层动作混合架构（`VrmAvatarController.gd`、`CharacterAnimator.gd`、`VrmaPlayer.gd`）**：
  - **Layer 0（底层动作）**：支持导入播放 `.vrma` 骨骼动画（播放 / 暂停 / 停止 / 循环 / 变速 / 进度条拖动）；未播放 VRMA 时由读取 `characterAnimations.json` 的 **`CharacterAnimator`** 驱动 10 种状态（`idle` / `walk` / `run` / `jumpStart` / `jumpAir` / `land` / `crouchIdle` / `crouchWalk` / `proneIdle` / `proneCrawl`）与 4 套手型（`relaxed` / `fist` / `open` / `flat`）Smoothstep 平滑过渡。
  - **Layer 1（外部 VMC 混切）**：支持来自本地 UDP VMC（如动捕软件）的 `upper_body` 上半身叠加或 `full` 全身接管，并在断流后平滑退回底层动作。
  - **Layer 2（表情与口型）**：叠加自动眨眼、语音 RMS 驱动 `aa` 口型、HUD 调试滑块与 Bot 定时表情混合（`BotExpressionMixer`）。
- **25Hz 标准同步（`OscVmcCodec.gd`）**：以 25Hz 收发 40 字节 `TRANSFORM` 与标准 OSC 1.0 `#bundle` VMC 全身骨骼/表情帧，严格对齐右手 Y-Up 坐标系与 180° 模型朝向边界。

### 3. 世界场景、XR 空间网格与 Jolt 物理（`src/world/`）
- **座位系统（`SeatingMath.gd`）**：与服务端共享确定性几何计算，支持 **`Round`**（3.75m 直径圆环围坐 `#1~#7` + 正北屏占焦点位）与 **`Side by side`**（0.96m 间距并排）布局，地面渲染座位圆盘导引，支持空座点击换座与 `R` 键回座。
- **XR 空间网格（`XrMeshCodec.gd`、`XrMeshWorld.gd`）**：实时解压同步 `xr_world_sync`（zlib 压缩、25 类语义着色、`WINDOW`/`DOOR` 半透明处理、语义聚类 3D 尺寸标签、线框模式切换），并生成 `ConcavePolygonShape3D` 交给 **Jolt Physics 3D** 处理地面承托、滑移与登阶。
- **头顶 3D 指示（`OverheadHud3D.gd`）**：玩家头顶名牌、说话状态绿点、多行聊天气泡、XR 空间照片气泡与 Bot `thinking` 状态气泡。

### 4. 3D 空间语音（`src/audio/VoiceEngine.gd`）
- 麦克风采集经 `AudioEffectCapture` 实时线性重采样为 **16kHz 单声道 20ms PCM16**，支持 **自由麦（VAD 可调阈值 + 拖尾）/ 按键说话（`V`）/ 静音 / 自听回环**。
- 远端每位玩家在头部挂载 **`AudioStreamPlayer3D`**（配 `AudioStreamGenerator` 与抖动缓冲）实现距离衰减与 3D 方位回放，并同步驱动头顶绿灯与 `aa` 唇动。

### 5. 沉浸式 HUD 与独立视频设置面板（`src/ui/hud/`、`src/ui/VideoSettings.gd`）
- **隐藏式 HUD**：默认不遮挡 3D 画面，左上角显示坐标/在线人数/RTT，左下角透明聊天流；按 `Tab` 弹出房间成员列表，按 `T` 快捷聊天，按 `F5` 切换第一/三人称（第一人称蹲/趴隐藏局部遮挡网格，疾跑自动前移相机）。
- **ESC 暂停菜单与独立视频设置面板（`VideoSettingsPanel.gd`）**：在 ESC 菜单点击 **「视频设置」** 打开独立设置弹窗，支持调节并持久化保存（`user://video_settings.cfg`）：
  - **渲染分辨率缩放**：`50% ~ 200%`
  - **抗锯齿**：关闭 / `FXAA` / `TAA` / `MSAA 2x` / `MSAA 4x` / `MSAA 8x` / `MSAA 4x + FXAA`
  - **各向异性过滤**：关闭 (1x) / `2x` / `4x` / `8x` / `16x`
  - **窗口模式**：全屏（独占全屏）/ 无边窗口化 / 自由窗口化
  - **全屏分辨率预设**：桌面原生 / `3840x2160` / `2560x1440` / `1920x1080` / `1600x900` / `1280x720`
- **表情 / 口型 / VRMA 面板**：在 ESC 右侧面板实时开关口型与手调 BlendShape，并导入播放 `.vrma`。

### 6. AI Bot / Agent 模式（`src/bot/`、`Main.gd`）
- **双模式复用同一 Godot 引擎**：可在设置页内切换 Bot 模式，或通过 CLI 参数 **`-- --bot`** 以独立 AI Agent 窗口启动（标题 `VRMLanBot (AI Agent)`，隔离读写 `user://bot_client_config.json` 与 `user://bot_config.json`，以 `Headless (0)` 身份进房）。
- **14 个 MCP 工具与网关透传**：通过 `vrm-bridge` 在本地（默认 `127.0.0.1:25600`，`Bearer Token` 鉴权）暴露 REST API、实时事件 WebSocket 与无状态 Streamable HTTP MCP Server（`POST /mcp`，共 14 个工具：`vrm_bot_get_state`、`vrm_bot_get_world_semantics`、`vrm_bot_get_vision`、`vrm_bot_get_photos`、`vrm_bot_poll_events`、`vrm_bot_session`、`vrm_bot_seat`、`vrm_bot_set_avatar`、`vrm_bot_move`、`vrm_bot_action`、`vrm_bot_expression`、`vrm_bot_vrma`、`vrm_bot_send_chat`、`vrm_bot_voice`）。
- **2.5D A\* 寻路与运动控制（`BotPathfinder.gd`、`BotController.gd`）**：结合 Jolt `PhysicsDirectSpaceState3D` 射线地形采样生成可通行网格，支持 `move_to`、`follow`（远距自动瞬移兜底）、`look_at` 与连续 `joystick` 移动。
- **离屏纯净视觉（`VisionCapture.gd`）**：通过隐藏 `SubViewport` 导出无 HUD 纯 3D JPEG（支持 `first_person` / `look_at` / `overview`），并返回视锥体内可见玩家列表与归一化包围盒。
- **局内 Bot 监视与接管**：顶部显示 Bot 托管状态与一键 **「人工接管」**，右下角提供可折叠的 **Sherpa-ONNX 实时流式语音识别（ASR）监视器**；支持扬声器输出静音（`muteOutputAudio`，保留嘴型动作）与不破坏资产的非永久性运行时节能渲染（`lowPowerRender`）。

---

## 快速开始

### 环境要求
- **Godot 4.7.2-stable**（`Forward Plus`）
- **Go 1.24+**（仅需从 `VRMLanServer` 重新编译更新 `bin/vrm-bridge.exe` 时需要，仓库通常已随附同步后的二进制）

### 1. 构建并同步 `vrm-bridge.exe`（在 `VRMLanServer` 仓库执行）

```powershell
cd E:\github\VRMLanServer
.\scripts\build-bridge.ps1
```

脚本会以 `CGO_ENABLED=0 -tags headless_bridge` 编译 `bin/client/vrm-bridge.exe`，并自动同步到 `E:\github\VRMLanGodot\bin\vrm-bridge.exe`。

### 2. 启动桌面客户端（普通玩家模式 `Desktop (2)`）

用 Godot 4.7.2 打开 `E:\github\VRMLanGodot\project.godot` 直接运行，或在命令行启动：

```powershell
& "D:\Program Files\Godot_v4.7.2-stable_win64\Godot_v4.7.2-stable_win64.exe" --path "E:\github\VRMLanGodot"
```

### 3. 启动独立 AI Bot 模式（`Headless (0)`）

Godot 会从 `--` 之后读取用户自定义启动参数：

```powershell
& "D:\Program Files\Godot_v4.7.2-stable_win64\Godot_v4.7.2-stable_win64.exe" --path "E:\github\VRMLanGodot" -- `
  --bot `
  --config "user://bot_client_config.json" `
  --bot-config "user://bot_config.json" `
  --api-addr "127.0.0.1:25600" `
  --server "127.0.0.1:25545" `
  --password "" `
  --room 0
```

支持的 CLI 参数说明：

| 参数 | 说明 |
| :--- | :--- |
| `--bot` | 以 AI Bot 托管模式启动（标题变为 `VRMLanBot (AI Agent)`，默认使用隔离的 `bot_client_config.json`） |
| `--config <path>` | 指定客户端配置文件路径（普通模式默认 `client_config.json`，Bot 模式默认 `user://bot_client_config.json`） |
| `--bot-config <path>` | 指定 Bot 网关配置文件路径（默认 `bot_config.json`） |
| `--api-addr <host:port>` | 覆盖 Bot HTTP / WS / MCP 服务监听地址（如 `127.0.0.1:25600`） |
| `--server <host:port>` | 启动后自动连接的目标 `VRMLanServer` 地址 |
| `--password <pwd>` | 自动连房时附带的房间密码 |
| `--room <id>` | 自动连房时进入的房间 ID（默认 `0` 公共大厅） |

---

## 局内快捷键

| 按键 / 操作 | 功能 |
| :--- | :--- |
| `W` `A` `S` `D` / 方向键 | 移动 |
| `Shift` | 疾跑（站姿） |
| `Space` | 跳跃（趴姿时先平滑起身） |
| `C` | 切换蹲下 / 站立 |
| `Z` | 切换趴下 / 站立 |
| `R` | 重置回到当前分配的座位坐标与朝向 |
| `T` | 聚焦左下角聊天输入框（`Enter` 发送，`ESC` 取消） |
| 左键点击 3D 画面 | 锁定鼠标进入视角操控 |
| `ESC` | 切换视角操控与管理菜单（含视频设置 / 房间 / 座位 / VRM / 语音面板） |
| `Tab` | 弹出 / 收起当前房间在线玩家列表 |
| `F5` | 切换第一人称 / 第三人称视角（自动保存至配置文件） |
| 鼠标滚轮 | 第三人称调节相机视距 |
| 按住 `V` | 按键说话（PTT）模式下发言 |

---

## 配置文件说明

配置文件存放在 Godot `user://` 用户数据目录及 Sidecar 工作目录下：

| 文件 | 用途 |
| :--- | :--- |
| `user://client_config.json`（或 Sidecar 默认 `client_config.json`） | 普通模式玩家档案（`profiles[]` / `activeUuid`）、模型库外链索引（`models[]`）、收藏服务器（`servers[]`）、内置服配置（`embeddedServer`）与 `cameraMode` |
| `user://bot_client_config.json` | `--bot` 模式独立隔离的档案、UUID 与头像配置，与普通客户端本地双开互不冲突 |
| `user://bot_config.json` | Bot 网关地址 `listenAddr`、`authToken`、VMC UDP 转发、混合模式 `vmcBlendMode`、静音与低功耗渲染选项及 ASR 设置 |
| `user://video_settings.cfg` | 独立视频设置持久化（`render_scale`、`aa_mode`、`anisotropy`、`window_mode`、`fullscreen_resolution`） |

---

## 目录结构

```text
VRMLanGodot/
├── project.godot                        # Godot 4.7.2 工程配置（Forward Plus + Jolt Physics 3D）
├── addons/
│   ├── vrm/                             # godot-vrm 插件（VRM 0.x/1.0 运行时解析与 SpringBone）
│   └── Godot-MToon-Shader/              # MToon 卡通着色器插件（已适配 FILMIC 抗过曝）
├── bin/
│   └── vrm-bridge.exe                   # Go 无头 Sidecar（由 VRMLanServer/scripts/build-bridge.ps1 生成）
├── cache/                               # 本地明文与内置服共享缓存目录
├── src/
│   ├── autoload/
│   │   ├── AppState.gd                  # 全局状态与信号总线（档案/房间/玩家/聊天/Bot/ASR）
│   │   └── BridgeClient.gd              # Sidecar 生命周期调度、REST 封装与 WS/RPC 路由
│   ├── net/
│   │   ├── BridgeTransport.gd           # 传输层抽象基类
│   │   └── GoSidecarTransport.gd        # vrm-bridge 子进程拉起、stdin EOF 托管与多线程 1MB 块传输
│   ├── avatar/
│   │   ├── characterAnimations.json     # 10 状态循环与 4 套手型数据配置
│   │   ├── CharacterAnimator.gd         # 数据驱动全身与手指状态机 + Smoothstep 混切
│   │   ├── LocalPlayerController.gd     # CharacterBody3D 移动、蹲趴跳、1P/3P 视角与 25Hz 上报
│   │   ├── OscVmcCodec.gd               # OSC 1.0 #bundle + 12B 二进制帧编解码 + 55 骨映射
│   │   ├── StickmanAvatar.gd            # 加载期间或无模型时的火柴人骨骼占位
│   │   ├── VrmAvatarController.gd       # 三层姿态融合、表情/口型/自动眨眼与 Bot 定时表情混合
│   │   ├── VrmLoader.gd                 # VRM 0.x/1.0 字节流加载、朝向对齐与多网格形态键修复
│   │   └── VrmaPlayer.gd                # .vrma 骨骼动画重定向与播放控制
│   ├── bot/
│   │   ├── BotController.gd             # Bot 移动/跟随/注视/摇杆控制与远距瞬移兜底
│   │   ├── BotPathfinder.gd             # 基于 Jolt 射线的 2.5D A* 空间寻路
│   │   └── VisionCapture.gd             # 离屏 SubViewport JPEG 抓拍与视锥玩家包围盒计算
│   ├── audio/
│   │   └── VoiceEngine.gd               # 16kHz PCM16 麦克风采集、VAD/PTT 与 3D 空间语音回放
│   ├── world/
│   │   ├── OverheadHud3D.gd             # 头顶名牌、绿点、聊天气泡、XR 照片气泡与 thinking 指示
│   │   ├── SeatingMath.gd               # 与服务端对齐的 Round / Side-by-side 座位计算
│   │   ├── WorldController.gd           # 场景管理、座位导引、远端玩家同步与 Bot 视觉/寻路协调
│   │   ├── XrMeshCodec.gd               # xr_world_sync 解压与 25 类语义解析
│   │   └── XrMeshWorld.gd               # 语义网格渲染、聚类 3D 标签、线框模式与 Jolt 碰撞体生成
│   └── ui/
│       ├── Main.tscn / Main.gd          # 根场景、CLI 参数解析、视频设置应用、11 项 Bot RPC 处理
│       ├── UiTheme.gd                   # 暗黑主题与 HiDPI 窗口缩放算法
│       ├── VideoSettings.gd             # 视频设置数据结构、归一化与视口/窗口应用
│       ├── lobby/
│       │   ├── LobbyView.gd             # 主大厅、档案/模型库/服务器/内置服弹窗
│       │   └── BotSettingsModal.gd      # Bot/MCP/ASR 独立设置与一键复制 MCP 配置弹窗
│       └── hud/
│           ├── InWorldHud.gd            # 隐藏式房内 HUD、ESC 菜单、Bot 接管条与 ASR 监视器
│           └── VideoSettingsPanel.gd    # ESC 菜单独立视频设置面板 UI
└── tests/                               # 12 个可独立运行的 Godot Headless 测试套件
```

---

## 运行无头测试

使用 `Godot_v4.7.2-stable_win64_console.exe` 在无需显卡窗口的情况下运行全部测试脚本：

```powershell
$godot = "D:\Program Files\Godot_v4.7.2-stable_win64\Godot_v4.7.2-stable_win64_console.exe"

# 主场景加载冒烟校验
& $godot --headless --path "E:\github\VRMLanGodot" res://src/ui/Main.tscn --quit

# 运行 tests/ 下全部单元测试与 E2E 集成测试
Get-ChildItem "E:\github\VRMLanGodot\tests\test_*.gd" | ForEach-Object {
    Write-Host "==> Running $($_.Name)" -ForegroundColor Cyan
    & $godot --headless --path "E:\github\VRMLanGodot" --script ("res://tests/" + $_.Name)
    if ($LASTEXITCODE -ne 0) { throw "Test failed: $($_.Name)" }
}
```

测试脚本覆盖范围：
- `test_vrm_samples.gd` / `test_vrma_player.gd` / `test_character_animator.gd` / `test_osc_vmc_codec.gd`：VRM 样本字节流加载、VRMA 播控、数据驱动全身状态机与 OSC/VMC 帧互通
- `test_seating_math.gd` / `test_xr_mesh_codec.gd` / `test_voice_engine.gd`：座位几何、XR 语义网格 zlib 解码与 Jolt 碰撞、16kHz PCM16 空间语音重采样与回放
- `test_protocol_and_hud.gd` / `test_video_settings.gd`：协议状态字段、HUD 面板与视频设置持久化及渲染应用
- `test_sidecar_e2e.gd`：自动拉起 `vrm-bridge.exe`、Token 鉴权、内置开服、WS 连接、加密头像上传解密回载与无僵尸退出
- `test_bot_core.gd` / `test_bot_e2e.gd`：Bot 2.5D A* 寻路、控制器与离屏视觉，以及 Sidecar Bot 网关 / 14 工具 MCP 端到端闭环（`vrm_bot_get_state`、`vrm_bot_get_vision`、`vrm_bot_set_avatar`、`vrm_bot_move`、`vrm_bot_expression`、`vrm_bot_vrma`、`vrm_bot_voice` 等）

---

## 相关项目

- 服务端、Go 核心库与 PICO XR SDK 仓库：`VRMLanServer`（`README.md`、`docs/architecture.md`、`docs/protocol.md`、`docs/godot-dev-plan.md`）
