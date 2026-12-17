# GoXRealm（Godot 端）系统架构与开发指南

本文档面向开发者，介绍 GoXRealm Godot 4.7.2 客户端（工程目录 `VRMLanGodot`，项目名 `GoXRealm`）的系统架构、Go Sidecar 通信边界、配置文件隔离、CLI 参数、目录结构与无头测试方式。各业务模块实现细节见 [功能模块详细说明](modules.md)。

---

## 1. 技术栈与工程规格

| 项目 | 当前配置 |
| :--- | :--- |
| 引擎与渲染后端 | Godot `4.7.2-stable`，PC 使用 Forward Plus，Quest 使用 OpenGL ES Compatibility |
| 物理引擎 | `Jolt Physics 3D` |
| VRM / 材质插件 | `addons/vrm`（`godot-vrm`）+ `addons/Godot-MToon-Shader`（`TONE_MAPPER_FILMIC` 抗过曝） |
| 网络与加密后端 | PC 使用独立的 `bin/vrm-bridge.exe`，Quest 使用进程内 `questbridge.aar`。两者复用 `VRMLanServer` 的 Go 客户端与内置服务端 |
| 用户数据目录 | `config/name="GoXRealm"`，并固定 `config/custom_user_dir_name="Godot/app_userdata/VRMLanGodot"` 以兼容既有配置 |
| 运行模式 | 普通桌面模式（`Desktop = 2`）、PC OpenXR 与 Quest 一体机（`XR = 1`）、AI Bot 托管模式（`Headless = 0`） |
| 自动化测试 | `tests/` 下的 Godot Headless 脚本和 Go 仓库 `VRMLanServer/src/client/questbridge/bridge_test.go` 的跨客户端联机测试 |

---

## 2. 总体架构与 Sidecar 通信边界

Godot 端处理 3D 渲染、物理碰撞、角色动作混合、OpenXR 交互、空间语音与 UI。下图展示 PC 端的独立进程架构。`Meta Quest` 导出预设通过 `quest` 特性选择 `AndroidAarTransport`，由 Kotlin 插件在应用内启动 Go Bridge，沿用同一套本机 HTTP、WebSocket 与远端房间协议。详情见 [Quest 开发与联机说明](quest.md)。

```mermaid
flowchart LR
    subgraph GodotApp["GoXRealm Godot 前端 (Godot 4.7.2 · Forward Plus + Jolt)"]
        UI["MainMenu (4 分页) / LobbyView / InWorldHud / QuickPanel / VideoSettingsPanel"]
        AVATAR["VrmLoader + VrmAvatarController + CharacterAnimator + VrmaPlayer + OscVmcCodec"]
        WORLD["WorldController + SeatingMath + XrMeshWorld + XrWorldCollisionRules + UsdWorldScene"]
        XR["OpenXrManager + OpenXrRig + XrAvatarIK + XrLocomotionSolver + XrWatchUiRig"]
        AUDIO["VoiceEngine (16kHz PCM16 采集 + AudioStreamPlayer3D)"]
        BOT["BotController + BotPathfinder + VisionCapture + AsrAssetDownloader"]
        BUS["AppState + BridgeClient + GoSidecarTransport"]
    end

    subgraph GoSidecar["bin/vrm-bridge(.exe) · 纯 Go 无头 Sidecar"]
        BR["回环 HTTP/WS Bridge (/bridge/* · X-Bridge-Token · stdin EOF 防僵尸)"]
        CORE["src/client/core + multi_server + embedded_server (加密 · 缓存 · 局域网发现 · 内置服)"]
        BGW["Bot 网关 (默认 127.0.0.1:25600 · REST + WS + 14 工具 MCP + Sherpa-ONNX ASR)"]
    end

    SRV["GoXRealm Server / 本机 EmbeddedServer (:25545)"]

    UI --> BUS
    AVATAR --> BUS
    WORLD --> BUS
    XR --> BUS
    AUDIO --> BUS
    BOT --> BUS
    BUS <-->|"127.0.0.1 HTTP + WS (多线程 1MB 分块传输)"| BR
    BR --> CORE
    BR --> BGW
    CORE <-->|"单端口 :25545 (HTTP + WS + UDP LAN)"| SRV
```

### 关键架构设计
- **进程生命周期与防僵尸机制**：`GoSidecarTransport.gd` 拉起 `bin/vrm-bridge.exe` 并生成随机 `X-Bridge-Token`；Sidecar 持续监听 `stdin EOF`，Godot 进程退出或崩溃时自动回收子进程，避免残留后台端口占用。
- **双模配置隔离**：普通模式与 `-- --bot` 模式分别读写独立的客户端配置文件（`user://client_config.json` vs `user://bot_client_config.json`），支持同机双开互不冲突。
- **三层动作混合与 25 Hz 同步**：`VrmAvatarController` 按 `Layer 0 (VRMA / CharacterAnimator)` → `Layer 1 (外部 UDP VMC / OpenXR IK)` → `Layer 2 (眨眼 / 语音口型 / 手动与 Bot 表情)` 叠加，通过 `OscVmcCodec` 以 25 Hz 收发标准 OSC 1.0 VMC 帧。

---

## 3. CLI 启动参数与配置文件

### CLI 参数（位于 `--` 之后）

| 参数 | 说明 |
| :--- | :--- |
| `--bot` | 以 AI Bot 托管模式启动（窗口标题 `GoXRealm Bot (AI Agent)`，默认读写 `user://bot_client_config.json`） |
| `--xr` | 启用 PC OpenXR（PCVR）模式并按需重拉起 XR 运行时 |
| `--config <path>` | 覆盖客户端配置文件路径 |
| `--bot-config <path>` | 覆盖 Bot 网关配置文件路径（默认 `user://bot_config.json`） |
| `--api-addr <host:port>` | 覆盖 Bot HTTP / WS / MCP 服务监听地址（默认 `127.0.0.1:25600`） |
| `--server <host:port>` | 启动后自动连接的目标服务器地址 |
| `--password <pwd>` | 自动连房时附带的房间密码 |
| `--room <id>` | 自动连房进入的房间 ID（默认 `0` 公共大厅） |

### 配置文件清单（位于 `user://`）

| 文件 | 用途 |
| :--- | :--- |
| `user://client_config.json` | 玩家档案（`profiles[]` / `activeUuid`）、VRM 外链模型库（`models[]`）、收藏服务器（`servers[]`）、内置服设置与视角偏好（`cameraMode`） |
| `user://bot_client_config.json` | Bot 模式隔离的档案、UUID 与默认形象 |
| `user://bot_config.json` | Bot 网关地址、Bearer Token、UDP VMC 透传与混合模式、静音、低功耗渲染及 ASR 设置 |
| `user://video_settings.cfg` | 渲染分辨率缩放、抗锯齿、各向异性过滤、窗口模式与全屏分辨率预设 |
| `user://dm_history.json` | 本地好友私信历史记录 |

---

## 4. 仓库目录结构

```text
VRMLanGodot/
├── README.md                              # 面向用户的项目与功能介绍
├── docs/
│   ├── architecture.md                    # 本文档：总体架构、边界、配置与测试指南
│   └── modules.md                         # 8 大功能模块与 21 组测试覆盖清单
├── project.godot                          # Godot 4.7.2 工程配置（GoXRealm · Forward Plus · Jolt）
├── addons/
│   ├── vrm/                               # godot-vrm（VRM 0.x/1.0 运行时加载与 SpringBone）
│   └── Godot-MToon-Shader/                # MToon 卡通着色器
├── bin/
│   └── vrm-bridge.exe                     # 纯 Go 无头 Sidecar（由 VRMLanServer/scripts/build-bridge.ps1 同步）
├── src/
│   ├── autoload/
│   │   ├── AppState.gd                    # 全局状态与信号总线（档案/多服/房间/玩家/聊天/社交/Bot/ASR）
│   │   └── BridgeClient.gd                # Sidecar 调度、REST 封装与 WS/RPC 路由
│   ├── net/
│   │   ├── BridgeTransport.gd             # 传输抽象基类
│   │   └── GoSidecarTransport.gd          # Sidecar 进程托管、Token 鉴权与多线程块传输
│   ├── avatar/                            # VRM 加载、三层动作混合、VRMA、角色状态机与 OSC/VMC 编解码
│   ├── world/                             # 世界控制、座位几何、XR 语义网格与碰撞规则、USD/GLB 场景与头顶 HUD
│   ├── xr/                                # PC OpenXR 管理器、Rig、IK、手势/手柄移动、空间面板与抬腕菜单
│   ├── audio/                             # 16kHz PCM16 语音采集、VAD/PTT 与 3D 空间回放
│   ├── bot/                               # Bot 运动控制、2.5D A* 寻路、离屏视觉抓拍与 ASR 资源下载器
│   └── ui/
│       ├── Main.tscn / Main.gd            # 根场景、CLI 解析、视频应用与 Bot RPC 处理
│       ├── UiTheme.gd / VideoSettings.gd  # 主题、HiDPI 缩放与视频设置持久化
│       ├── menu/                          # 四分页主菜单（MainMenu / WorldsTab / AvatarsTab / SocialTab / SettingsTab）
│       ├── lobby/                         # 兼容大厅弹窗（LobbyView / BotSettingsModal）
│       └── hud/                           # 房内 HUD、快捷面板与独立视频设置面板
└── tests/                                 # 21 个可独立运行的 Godot Headless 测试脚本（test_*.gd）
```

---

## 5. 无头测试与 Sidecar 同步

### 同步更新 `vrm-bridge.exe`（在 `VRMLanServer` 仓库执行）

```powershell
Set-Location E:\github\VRMLanServer
.\scripts\build-bridge.ps1
```

### 运行全部 21 组 Godot 无头测试（无需显卡窗口）

```powershell
$godot = "D:\Program Files\Godot_v4.7.2-stable_win64\Godot_v4.7.2-stable_win64_console.exe"

# 1. 主场景加载冒烟校验
& $godot --headless --path "E:\github\VRMLanGodot" res://src/ui/Main.tscn --quit

# 2. 逐一运行全部单元测试与 E2E 集成测试
Get-ChildItem "E:\github\VRMLanGodot\tests\test_*.gd" | Sort-Object Name | ForEach-Object {
    Write-Host "==> Running $($_.Name)" -ForegroundColor Cyan
    & $godot --headless --path "E:\github\VRMLanGodot" --script ("res://tests/" + $_.Name)
    if ($LASTEXITCODE -ne 0) { throw "Test failed: $($_.Name)" }
}
```
