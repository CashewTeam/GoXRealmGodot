# GoXRealm（Godot 端）功能模块详细说明

本文档按功能域拆解 `VRMLanGodot` 各源码模块的职责与关键行为，配合 [系统架构与开发指南](architecture.md) 查阅。

---

## 1. 全局状态总线与 Go Sidecar 传输层

| 文件 | 职责与关键实现 |
| :--- | :--- |
| `src/autoload/AppState.gd` | 全局状态单例与信号总线：维护多服务器连接状态、当前房间/世界资产进度、玩家与档案、好友与私信未读数、公聊流、语音状态、Bot 托管与 ASR 转写缓冲 |
| `src/autoload/BridgeClient.gd` | 统一封装对 `vrm-bridge` 的 REST 请求、WebSocket 事件流分发、双向 Bot RPC 处理以及资产/封面/世界拉取 |
| `src/net/BridgeTransport.gd` & `GoSidecarTransport.gd` | 拉起并守护 `bin/vrm-bridge.exe`（随机 `X-Bridge-Token`、`stdin EOF` 防僵尸退出、多线程 1 MB 分块收发），自动传递普通模式或 Bot 模式隔离配置路径 |

---

## 2. 主菜单、社交与房内 HUD（`src/ui/`）

| 文件 | 职责与关键实现 |
| :--- | :--- |
| `src/ui/Main.tscn` & `Main.gd` | 根场景入口：解析 CLI 参数（`--bot`、`--xr`、`--server` 等）、切换窗口标题（`GoXRealm` / `GoXRealm Bot (AI Agent)`）、应用视频与节能渲染设置、响应 Sidecar 的 Bot RPC（连接/换座/移动/视觉/表情/语音等） |
| `src/ui/menu/MainMenu.gd` | 顶栏四分页导航容器（品牌标题 `GoXRealm` + `世界 / 角色 / 社交 / 设置`） |
| `src/ui/menu/WorldsTab.gd` | 左侧多服务器与本地内置服务端启动卡片、局域网扫描、右侧带封面图的房间列表、创建房间与进房 |
| `src/ui/menu/AvatarsTab.gd` | 多角色档案切换与本地 VRM 模型库管理（外链原路径登记、别名编辑与重定位） |
| `src/ui/menu/SocialTab.gd` | 好友管理、在线状态展示、房间公聊与 1v1 私信聊天窗口 |
| `src/ui/menu/SettingsTab.gd` | 分区设置中心：服务器管理、内置服务端配置（默认名 `GoXRealm Embedded`）、视频画质、语音设备、Bot/MCP 配置及 Sherpa-ONNX ASR 一键下载与检测 |
| `src/ui/lobby/LobbyView.gd` & `BotSettingsModal.gd` | 大厅弹窗组件与 Bot / MCP / VMC / ASR 独立配置弹窗（含「一键复制 MCP 配置 JSON」） |
| `src/ui/LoadingBanner.gd` | 桌面与 XR 共用的加载进度条。连接和读取角色时显示等待动画，模型解析按阶段显示进度，空间网格按已收到的块数显示进度 |
| `src/ui/hud/InWorldHud.gd` & `InWorldQuickPanel.gd` & `VideoSettingsPanel.gd` | 隐藏式房内 HUD（左上坐标与 RTT、左下透明聊天、Tab 玩家表、Bot 接管条与可折叠 ASR 监视器）、ESC 快捷与管理面板及独立视频设置弹窗 |
| `src/ui/UiTheme.gd` & `VideoSettings.gd` | 暗黑主题样式、Windows/macOS HiDPI 缩放以及 `user://video_settings.cfg` 归一化与视口应用 |

---

## 3. VRM 形象渲染与三层动作管线（`src/avatar/`）

| 文件 | 职责与关键实现 |
| :--- | :--- |
| `src/avatar/VrmLoader.gd` | 基于 `godot-vrm` 从字节流运行时加载 VRM 0.x / 1.0，自动对齐角色朝向、修复多子网格形态键绑定、配置 SpringBone 动态骨重置 |
| `src/rendering/GltfTextureMipmaps.gd` | PC、PCVR 和 Quest 共用的运行时贴图导入扩展。加载本地和远端 VRM、世界 GLB 时为内嵌 JPEG、PNG、WebP 生成 mipmap，线性过滤材质启用各向异性过滤，保留最近邻材质的采样方式。MToon 着色器在主色、阴影色和法线贴图上使用各向异性过滤。 |
| `src/avatar/StickmanAvatar.gd` | 无模型或下载加载期间的轻量火柴人骨骼占位 |
| `src/avatar/VrmAvatarController.gd` | 三层动作混合核心：`Layer 0`（VRMA / `CharacterAnimator`）+ `Layer 1`（外部 UDP VMC `upper_body` / `full` 或 OpenXR IK）+ `Layer 2`（自动眨眼、语音口型、手动与 Bot 表情混合） |
| `src/avatar/CharacterAnimator.gd` & `characterAnimations.json` | JSON 数据驱动的 10 状态全身动作（站/走/跑/跳/蹲/趴）与 4 套手型 Smoothstep 过渡状态机 |
| `src/avatar/VrmaPlayer.gd` | `.vrma` 骨骼动画解析、重定向与播控（播放/暂停/停止/循环/变速/进度拖动） |
| `src/avatar/LocalPlayerController.gd` | 基于 `CharacterBody3D` 的桌面键鼠移动、蹲趴跳、一/三人称相机（含远距裁切优化与蹲趴遮挡处理）以及 25 Hz 姿态/变换上报 |
| `src/avatar/OscVmcCodec.gd` | 40 字节 `TRANSFORM` 与 OSC 1.0 `#bundle` VMC 全身 55 骨/表情帧编解码 |

---

## 4. 空间世界、XR 网格碰撞与 USD/GLB 场景（`src/world/`）

| 文件 | 职责与关键实现 |
| :--- | :--- |
| `src/world/WorldController.gd` | 房间场景总控：协调座位导引、远端玩家实例同步、XR 网格与 USD 世界切换、OpenXR 模式进入及 Bot 寻路/视觉抓拍 |
| `src/world/ModelLoadQueue.gd` | 在后台串行导入 VRM、VRMA 和 GLB，避免同时修改 Godot 全局 glTF 扩展列表。世界模型优先，主线程只接收当前有效的结果。退房或更换角色会撤销待处理任务并丢弃过期结果 |
| `src/world/SeatingMath.gd` | 与服务端一致的确定性 `Round`（3.75m 圆环）与 `Side by side`（0.96m 并排）座位几何计算 |
| `src/world/XrMeshCodec.gd` & `XrMeshWorld.gd` | 解压 `xr_world_sync` 网格块，渲染 25 类语义材质（门窗半透明、线框切换、聚类 3D 尺寸标签）并构建 Jolt `ConcavePolygonShape3D` 碰撞体 |
| `src/world/XrWorldCollisionRules.gd` | 与 PICO 端对齐的碰撞规则：补齐 `Y0` / `-Y` 与楼梯上方安全区防穿模机制，同时允许玩家穿门与穿窗 |
| `src/world/UsdWorldScene.gd` | 加载服务端托管并转换/下发的 `.glb` 世界模型，应用绕世界原点的 XYZ 旋转矫正，并构建静态可行走物理碰撞 |
| `src/world/OverheadHud3D.gd` | 远端玩家头顶 3D 名牌、说话绿点、多行聊天气泡、XR 空间照片气泡与 Bot `thinking` 状态提示 |

---

## 5. PC OpenXR（PCVR）子系统（`src/xr/`）

| 文件 | 职责与关键实现 |
| :--- | :--- |
| `src/xr/OpenXrManager.gd` & `OpenXrRig.gd` | 管理 OpenXR 运行时初始化、桌面与 XR 切换重拉起以及 `XROrigin3D` / 头手与手柄追踪树 |
| `src/xr/XrAvatarIK.gd` | PCVR 下基于头显与双手/手柄追踪的实时全身/双臂 IK 解算 |
| `src/xr/XrLocomotionSolver.gd` & `XrLocomotionFeedback3D.gd` | OpenXR 摇杆/手势移动、转向、传送解算与 3D 传送弧线/落点视觉反馈 |
| `src/xr/XrWatchPoseSolver.gd` & `XrWatchUiRig.gd` | 与 PICO 端 `WatchPoseSolver.kt` 对齐的 GDScript 左手抬腕姿态解算与腕上空间 UI 承载 |
| `src/xr/XrSpatialUiPanel.gd` & `XrUiPointer.gd` & `XrControllerVisual3D.gd` | 3D 空间 UI 面板投影、交互射线指针与手柄 3D 外观模型 |

---

## 6. 3D 空间语音与 AI Bot 子系统（`src/audio/`、`src/bot/`）

| 文件 | 职责与关键实现 |
| :--- | :--- |
| `src/audio/VoiceEngine.gd` | 经 `AudioEffectCapture` 采集并线性重采样为 16 kHz 单声道 20 ms PCM16，支持自由麦（VAD 可调阈值）/ 按键说话（`V`）/ 静音 / 自听回环；远端每名玩家头部挂载 `AudioStreamPlayer3D` + 抖动缓冲并驱动 `aa` 唇动 |
| `src/bot/BotController.gd` & `BotPathfinder.gd` | 结合 Jolt 射线采样地形生成 2.5D A\* 导航网格，支持 `move_to`、`follow`（远距瞬移兜底）、`look_at` 与 `joystick` 移动 |
| `src/bot/VisionCapture.gd` | 通过独立隐藏 `SubViewport` 导出无 HUD 纯 3D JPEG（支持 `first_person` / `look_at` / `overview`）及视锥内可见玩家清单与归一化包围盒 |
| `src/bot/AsrAssetDownloader.gd` | 自动下载并校验 `sherpa-onnx` 运行时与双语 Zipformer 流式 ASR 模型至 `user://asr/` |

---

## 7. 无头测试覆盖矩阵（`tests/`，共 21 组）

| 类别 | 测试脚本 |
| :--- | :--- |
| **形象、动画与 VMC** | `test_vrm_samples.gd`、`test_vrma_player.gd`、`test_character_animator.gd`、`test_osc_vmc_codec.gd` |
| **世界、座位、XR 碰撞与 USD** | `test_seating_math.gd`、`test_xr_mesh_codec.gd`、`test_xr_world_collision.gd`、`test_xr_world_e2e.gd`、`test_usd_world.gd` |
| **PC OpenXR 运行时** | `test_xr_avatar_ik.gd`、`test_xr_locomotion.gd`、`test_xr_watch_pose.gd`、`test_xr_runtime_integration.gd` |
| **UI、社交、语音与视频** | `test_main_menu_and_social.gd`、`test_protocol_and_hud.gd`、`test_video_settings.gd`、`test_voice_engine.gd` |
| **Sidecar 与 AI Bot E2E** | `test_sidecar_e2e.gd`、`test_bot_core.gd`、`test_bot_e2e.gd`、`test_bot_asr_downloader.gd` |
