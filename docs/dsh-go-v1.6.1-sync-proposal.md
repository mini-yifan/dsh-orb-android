# DSH Orb 安卓端合入 DSH Go（`v1.0.16` ~ `v1.6.1`）第一梯队功能讨论稿

> 本文档为讨论与范围对齐稿，仅列出拟从上游 `ccch1mneyyy/dsh-Go` 引入 **DSH Orb 安卓端** 的「第一梯队」功能、保留项、裁剪边界、冲突点与落地路线对比。

---

## 1. 背景与版本基线

* **`dsh-orb-android` 当前基线**：应用版本 `0.1.8+1`（[app/pubspec.yaml](../app/pubspec.yaml)），于 `2026-11-10` 从上游 `ccch1mneyyy/dsh-Go` 提交 `8f31b2ed`（`v1.0.15` 发布后不久）快照派生。
* **上游目标基线**：`ccch1mneyyy/dsh-Go v1.6.1`，完整覆盖 `v1.0.16`、`v1.1.0`、`v1.2.0`、`v1.3.0`、`v1.4.0`、`v1.4.1`、`v1.5.0`、`v1.6.0`、`v1.6.1` 共 9 个正式版本。
  * `v1.6.1` 之后 `main` 分支上尚未打 Tag 的改动（2026-12-01 ~ 12-04）默认不纳入一期范围，仅在文末第 5 节作备忘。

### 1.1 必须保留的 DSH Orb 独有定制

合入任何上游更新时，以下 5 块 Orb 核心定制必须完整保留、不能被覆盖或退化：

1. **Mesh 互联体系**：`app/lib/ui/mesh/`、`app/lib/state/mesh_state.dart`、相关本地化与路由入口。
2. **Orb 悬浮条 / 书签 / 悬浮语音胶囊 / 后台代理模式**：Android 原生 `PetOverlay.kt`、`Orb*.kt`，Flutter 侧 `app/lib/pets/orb_*.dart`，以及运行时桥接 `runtime/bridge/dsh-go-bridge/lib/background-agent.js`、`phone-background.patch.yml`。
3. **手机操控定制**：`ScreenshotShare.kt`（截图保存到 Downloads 并复制剪贴板）、坐标点击视同普通元素点击的策略以及对应的安全门与提示词调整。
4. **默认自动启用本机工作区**：`workspaces_state.dart`、`sessions_state.dart`、`chat_state.dart` 中本机引擎自动开启默认工作区并将默认对话路由进去的行为。
5. **独立品牌与构建/发布链路**：DSH Orb 品牌名称与桌面图标、构建期预装插件工具链（`runtime/lib/rtbuild.py`、`runtime/lib/repack-rootfs.py`）、`dshorb.top` / GitHub Releases + 阿里云 OSS 兜底更新与自托管发布脚本（`app/lib/update/update_config.dart`、`tooling/publish_*.py`）。

### 1.2 明确不在本次范围内（不引入）

为保持 DSH Orb 安卓端轻量、专注「跨端互联 + 悬浮球 + 手机自动化」定位并控制维护成本，本次**不引入**：

* **酒馆模式（Tavern）** 及其角色卡、世界书、群聊、整页画布与模式切换框架
* **伙伴小屋完整模式与悬浮伙伴**（避免与 Orb 悬浮条体系冲突，同时不引入其独立 Agent 会话与本地向量记忆包）
* **创意工坊（Workshop）** 与外部主题/工坊账号联动
* **语音模块（Speech）** 的实时语音通话与回复朗读（保留 Orb 自己的悬浮语音输入）
* **声音与触感引擎（Feel）**、**视频/动图壁纸、小鲸鱼默认开屏动画、9 种界面特效、小粉鱼与「让 AI 做一只宠物」**
* **满月纪念求 Star 弹窗**、**iOS / 鸿蒙（OHOS）多平台工程与运行时代码**、**DSH Go 官方更新源与统计上报配置**

---

## 2. 第一梯队拟引入功能总览表

| 编号 | 功能组 | 上游来源版本 | 核心收益 | 与现有 Orb 冲突程度 | 是否需重编原生 / 运行时 |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **G1** | 引擎底座与底层稳定性升级 | `v1.0.16` ~ `v1.5.0` | Android 10+ 冷启动 ~5s 降至 ~1.5s，省磁盘空间，补齐百余项落盘/清锁/DNS 修复 | 中（需对齐 `rtbuild.py` 与增量更新） | **是（Android + Linux 运行时）** |
| **G2** | 手机操控核心可靠性与交互升级 | `v1.0.16` ~ `v1.4.0` | 后台屏与 Shell 自恢复不死锁、三档确认与白名单、悬浮岛进度、技能复用 | **高**（触及 `PhoneCore.kt`、`SafetyGate.kt` 等定制文件） | **是（Android 原生 + 桥接）** |
| **G3** | 对话体验、右侧栏重做与 PR 追踪 | `v1.0.16` ~ `v1.6.0` | 侧栏改参数/追 PR/看 `tokens/秒`、跨屏选字、长回复与长输出不卡顿、长图分享 | 低 ~ 中（UI 需隐藏「朗读」入口） | 否（纯 Flutter） |
| **G4** | 远程主机增强与后台运行保活 | `v1.0.16` / `v1.3.0` / `v1.4.1` | 远程连接独立保活防杀后台、远程对话加密备份恢复、App 内直开远程网页版 | 中（需协调多个前台服务通知与权限） | **是（Android 前台服务）** |
| **G5** | 模型渠道与插件管理补齐 | `v1.0.16` / `v1.4.0` / `v1.5.0` / `v1.6.0` | App 内直选 `.tgz` 安装插件、OpenAI ChatGPT 订阅渠道、自定义请求头 | 低 ~ 中（与 `rtbuild.py` 运行时互补） | **是（含 `provider-discovery`）** |

---

## 3. 五大功能组逐项拆解

### 组 1：引擎底座与底层稳定性升级（`v1.0.16` ~ `v1.5.0`）

* **包含内容**
  1. **`tawcroot` 加速启动**（`v1.0.16` 实验、`v1.3.0` 起 Android 10+ 默认启用）：启动耗时约从 ~5s 降至 ~1.5s，装包与 `apt` 明显加快；启动失败自动退回兼容模式（PRoot）且不弹故障卡，卓易通上 PRoot 失败时提供一键切 `tawcroot` 引导。
  2. **PRoot 升级至 `5.1.107.102` + 存储优化**：修复硬链接模拟问题；首次安装与更新引擎时跳过全零页，显著减少磁盘占用（`v1.5.0`）。
  3. **稳定性修复合集**：直接启动模式会话/附件/文件落盘、磁盘满提示与恢复、请求断开/进程被杀后的空锁与残标清理、带「保留」重置不丢硬链接内容、诊断与日志凭据打码、修复本机会话列表超 8 MB 加载失败、多 DNS 首台拒绝即失败、重启锁死、开着 `tawcroot` 升级误报不兼容、同一路径图片覆盖后旧消息误显示新图等。
* **涉及的上游主要模块/文件**
  * `runtime/tawcroot/`（`build.py`、`source.json`、`bind-aware-oracle.diff`、`shm-bind-precedence.diff`）
  * `runtime/build-runtime.sh`、`runtime/lib/rtbuild.py`、`runtime/direct/`、`runtime/locks/`
  * `app/lib/runtime/`（`local_footprint.dart`、`runtime_bridge.dart`、`runtime_state.dart`、`container_paths.dart`、`local_paths.dart`）
* **与 DSH Orb 的冲突与注意点**
  * 需核对 `runtime/lib/rtbuild.py` 中 Orb 预装第三方 `.tgz` 插件与 `repack-rootfs.py` 逻辑，确保 `tawcroot` 目录结构与跳过全零页解压兼容。
  * 需延续「增量更新保留用户 `apt`/pip/工作区」机制，避免老用户升级引擎被清空环境。
* **建议验证项**
  * 冷启动耗时对比、`tawcroot` 失败回退 PRoot、带预设插件重打包 Rootfs、老版本引擎保留环境覆盖升级。

---

### 组 2：手机操控核心可靠性与交互升级（`v1.0.16` ~ `v1.4.0`）

* **包含内容**
  1. **后台屏与 Shell 连接自恢复**（`v1.0.16`）：首次连接失败不再永久不可用、App 升级后不复用旧服务、后台资源残留时也能完成释放（解决 #1096、#1104）；修复部分机型（如 vivo）无法读回结果及 Android 10 Shizuku「身份改变」报错。
  2. **三档确认与 App 白名单**（`v1.2.0`）：确认细化为「允许一次 / 本轮允许 / 取消」，设置支持配置「始终允许」App 列表；停止仅作用于当前轮，下轮自动恢复；免确认模式下截图和点击不再弹确认卡。
  3. **交互与引导精简**（`v1.0.16` / `v1.1.0`）：不打扰模式简化准入（选好通道连上即用）；主屏读不到当前应用时改为确认一次而非直接拒绝；操作页只显示当前缺失的权限或步骤（Root/Sui 折叠、自检独立成页）；屏幕边缘柔和色带与可拖动贴边悬浮条。
  4. **悬浮岛进度与「手机技能」复用**（`v1.4.0`）：操控进度显示在屏幕顶部悬浮岛或支持的系统灵动岛；任务完成后可保存操作做法为「手机技能」，下次直接调用。
* **涉及的上游主要模块/文件**
  * `app/lib/phone/`（`phone_approval.dart`、`phone_channel.dart`、`phone_self_check.dart`、`phone_skill.dart`、`phone_skill_replay.dart`、`android_shell_channel.dart`）
  * `app/lib/ui/phone/`（新增 `always_allow_page.dart`、`phone_skills_page.dart`、`phone_skill_detail_page.dart`、`system_actions_page.dart` 等）
  * `app/android/.../phone/`（`PhoneCore.kt`、`SafetyGate.kt`、`PhoneTaskDriver.kt`、`PhoneDisplaySelection.kt`、`background/`、`a11y/`、`shell/`、`skills/`）
* **与 DSH Orb 的冲突与注意点（高风险区）**
  * 本地仓库对 `PhoneCore.kt`、`SafetyGate.kt`、`PhoneTaskDriver.kt`、`PhonePrompt.kt`、`PhoneToolCatalog.kt`、`SystemActions.kt`、`MainScreenDriver.kt` 已有定制，并新增了 `ScreenshotShare.kt`（截图存 Downloads 并写剪贴板，且坐标点击视同普通元素点击）。
  * **原则**：必须人工逐文件合并，保留 `ScreenshotShare` 工具注册、坐标点击策略以及 Orb 后台代理触发手机操控的路径，切忌整目录覆盖。
  * 上游「悬浮岛/贴边悬浮条」的窗口层级需与 Orb 自身悬浮条（`OrbStrip.kt` / `PetOverlay.kt`）确认互不遮挡、不抢焦点。
* **建议验证项**
  * 无障碍 / Shizuku 断连重连、不打扰模式后台屏执行与释放、三档确认与始终允许列表、截图保存到相册/剪贴板工具回归、悬浮岛与 Orb 悬浮球同时开启时的窗口兼容。

---

### 组 3：对话体验、右侧栏重做与 GitHub PR 追踪（`v1.0.16` ~ `v1.6.0`）

* **包含内容**
  1. **右侧栏信息页重做**（`v1.4.1` / `v1.5.0`）：
     * 顶部显示可点击重命名的标题，以及用时、步骤、改动文件、`tokens/秒`（输出 token ÷ 解码时长）和上下文占用，点击数字直达对话详情对应页签。
     * 直接在侧栏修改模型、思考深度、权限、计划模式；按需展开进度、后台任务与子代理；对话详情增加「后台」页签，顶栏状态行显示运行中后台任务数。
  2. **工作区 GitHub PR 实时追踪**（`v1.5.0` / `v1.6.0`）：
     * 当工作区为 GitHub 仓库且当前分支存在 PR 时，侧栏信息页显示 PR 行（编号、CI 状态圆点、通过项数与评审结论，查遍 `upstream`/`origin`/推送远端并优先展示开着的 PR）；展开查看检查列表、评审与可合并状态；支持设备端登录 GitHub 查看私有仓库。
  3. **长文本与大输出性能优化**（`v1.0.16` / `v1.2.0`）：
     * 长回复分块渲染，流式输出只重排最后一块；超长工具输出中间折叠只显头尾，点击「查看全部」进入独立全文页支持跳转首尾与全量复制。
  4. **跨屏长按选字与消息操作**（`v1.3.0` / `v1.5.0`）：
     * 长按消息直接选中词汇，拖动手柄至边缘自动滚动跨屏选长段落；支持复制、引用（含引用自己发的消息）、分享、全选。
  5. **会话检索、分享长图与交互修缮**（`v1.0.16` ~ `v1.5.0`）：
     * 按用户提问内容与回复摘要搜索会话（支持中文子串）；分享成图片时生成完整正文长图不截断；支持删除已归档会话、关闭新对话首页建议；修复排队消息点「立即发送」挂起问题；修复模型列表 404 引导与长模型名截断。
* **涉及的上游主要模块/文件**
  * `app/lib/ui/session/`（`conversation_panel.dart`、`conversation_overview.dart`、`session_detail_page.dart`、新增 `pull_request_panel.dart`）
  * `app/lib/ui/chat/`（`chat_rows.dart`、`chat_header.dart`、`output_page.dart`、`render/`、`turn_summary.dart`、`usage_sheet.dart`）
  * `app/lib/ui/replay/`、`app/lib/state/sessions_state.dart`、`app/lib/state/chat_state.dart`
* **与 DSH Orb 的冲突与注意点**
  * 不引入语音模块时，跨屏选字菜单与消息更多菜单里需屏蔽/隐藏「朗读」按钮，避免出现无效入口。
  * `chat_state.dart`、`sessions_state.dart` 中保留 Orb 默认工作区自动路由逻辑，同时确认 Mesh 远端会话页面（`mesh_session_page.dart`）与新版 `chat_rows.dart` 兼容。
* **建议验证项**
  * 右侧栏切换参数与详情跳转、GitHub 公开/私有库 PR 状态刷新、超长命令输出全文页、跨屏长按选字、长图完整导出、Mesh 会话流渲染正常。

---

### 组 4：远程主机增强与后台运行保活（`v1.0.16` / `v1.3.0` / `v1.4.1`）

* **包含内容**
  1. **远程连接保活 & 本机后台运行保护**（`v1.3.0` / `v1.4.1`）：
     * 连上远程主机后由独立前台服务维持连接：切后台或息屏不再受 App 自设时限限制，也不会顺带拉起本机引擎。
     * 设置新增后台运行保护（默认关），提供静音音频与保护性大致定位保活选项；若系统强制回收则如实展示状态。
  2. **连接状态细化 & DS Bot 走中继**（`v1.4.1`）：
     * 远程主机时顶栏将「主机连接」与「会话同步」拆开显示，中继直显实际线路；支持中继上通过 `dsBot/call`、`dsBot/feed` 访问 DS Bot（安全重放读操作重试，不重复执行写操作）。
  3. **远程对话加密备份与跨主机恢复**（`v1.3.0`）：
     * 将远程主机对话加密备份到手机本地，并恢复到原主机或另一台主机（新建对话不覆盖）。
  4. **App 内直开远程主机 DSH 网页版**（`v1.3.0`）：
     * 在 App 内直接打开远程主机网页版而不把登录凭据暴露给系统浏览器；服务繁忙时给出明确排队提示。
  5. **SSH 连接增强**（`v1.0.16`）：
     * 支持认证后压缩传输以及直接连接主机上已有实例。
* **涉及的上游主要模块/文件**
  * `app/lib/remote/remote_background.dart`、`app/lib/remote/session_backup/`、`app/lib/ui/remote/session_backup_page.dart`、`app/lib/ui/remote/remote_web/`
  * `app/lib/runtime/background_protection.dart`、`android_background_turns.dart`、`continued_run.dart`、`background_pause.dart`
  * `app/android/` 对应前台保活 Service 与 `AndroidManifest.xml` 权限声明
* **与 DSH Orb 的冲突与注意点**
  * 需核对新增远程保活前台服务与现有 Orb 悬浮窗服务、Mesh 连接保活的生命周期与通知栏合并/文案，确保符合 Android 14+ `foregroundServiceType` 规范。
  * 如果不需要「保护性后台定位」引起额外的敏感权限疑虑，可讨论只保留静音音频保活或默认隐藏定位选项。
* **建议验证项**
  * 远程主机息屏/后台长连接保持、未开本机引擎纯连远程主机时不误启动 Linux 运行时、远程对话备份与跨机恢复、SSH 连接已有实例。

---

### 组 5：模型渠道与插件管理补齐（`v1.0.16` / `v1.4.0` / `v1.5.0` / `v1.6.0`）

* **包含内容**
  1. **App 内直接从本地导入 `.tgz` 插件包**（`v1.6.0`）：
     * 用户在 Android 上直接通过文件选择器选中 `npm pack` 打出的 `.tgz` 插件包即可安装到本地引擎，不再强依赖重新编包或远程市场。
  2. **插件列表与市场体验修复**（`v1.0.16` / `v1.3.0` / `v1.5.0`）：
     * 已安装插件支持筛选；首次进入插件市场弹出第三方插件风险确认（`market_disclaimer.dart`）；修复插件配置页 API Key 填不进去的输入框 bug。
  3. **OpenAI 官方 ChatGPT 订阅渠道（含图片发送）**（`v1.4.0` / `v1.4.1`）：
     * 本机引擎支持通过 ChatGPT 账号授权登录并使用账号可用模型，按官方模型能力支持发图。
  4. **自定义渠道请求头**（`v1.0.16`）：
     * 自定义模型渠道支持配置自定义 HTTP 请求头，并同时应用于模型发现接口。
* **涉及的上游主要模块/文件**
  * `app/lib/ui/plugins/`（`plugin_actions.dart`、`installed_tab.dart`、`market_disclaimer.dart`、`config/`）
  * `runtime/provider-discovery/`（`build.mjs`、`generate.py`、`source.patch`）
  * `app/lib/ui/providers/`（`subscription_page.dart`、`provider_form_page.dart`）
* **与 DSH Orb 的冲突与注意点**
  * 需确认本地 `.tgz` 导入安装路径与 `rtbuild.py` 预装的 Mesh 插件在同一套插件清单体系下不冲突（可同页查看、禁用/卸载互不干扰）。
  * `provider-discovery` 构建产物需合入 `runtime/build-runtime.sh`。
* **建议验证项**
  * 选择本地 `.tgz`（如测试插件）导入并启用成功、插件 API Key 保存生效、ChatGPT 订阅 OAuth 授权与发图、自定义渠道 Header 模型拉取。

---

## 4. 两种工程落地路线对比

| 维度 | 方案 A：保留当前底座，按功能组拆 4 阶段移植 | 方案 B：底座整体升至 `dsh-Go v1.6.1`，叠加 Orb 定制并裁剪非一期模块 |
| :--- | :--- | :--- |
| **工作节奏** | 增量推进（M1 引擎底座 → M2 对话/插件/渠道 → M3 远程保活 → M4 手机操控），每步可独立发版 | 前期集中完成一次大升级与裁剪，随后直接出完整新底座版本 |
| **漏依赖风险** | **较高**。`tawcroot`、手机操控、`Android` 后台保活与 `runtime_state` / `bridge` 耦合深，单拆容易漏掉配套修复 | **极低**。`v1.0.16 ~ v1.6.1` 数百项稳定性和并发修复天然完整对齐 |
| **冲突处理方式** | 每次小范围对照上游 diff 人工搬运，累计工作量反而可能更大 | 一次性把 Orb 的 5 块定制（以补丁/分支清晰重放）叠回 `v1.6.1`，并用功能开关或裁剪移除酒馆/工坊/语音/伙伴重做 |
| **后续跟进上游** | 越往后与上游差异越散，再升 `v1.7+` 难度增大 | 目录与底层与上游保持一致，未来追更成本低 |
| **适合前提** | 只打算挑走其中极少数（2~3 个）相对独立的点 | **打算拿走第一梯队 5 组全部功能（当前场景）** |

**初步建议**：既然决定将第一梯队 5 组全部纳入，**方案 B 在总体工程成本与稳定性上更有优势**——先把 Android 端和 `runtime/` 对齐到 `v1.6.1`（不拉入 `ios/`、`ohos/`、`tavern`、`workshop`、`speech`、`feel` 等无关模块），再把 Orb 的 5 块定制精确合入并跑通全量自检与真机验证。如果希望稳妥分批上线，也可以先确认「要哪些子项」再最终拍板路线。

---

## 5. 可选附带项备忘（`v1.6.1` 之后 `main` 未发版项）

以下功能合入于 2026-12-01 ~ 12-04 的 `dsh-Go main`，尚未正式打版本发布。**默认建议暂不纳入一期**，仅列作参考：

1. **PRoot `5.1.107.104`**（`ab3b882d`）：小幅版本递进。
2. **对话流内联预览读图结果 & 折叠工具组微缩图条**（#2589）：读图交互体验较好，代码范围相对独立。
3. **富文件预览**（#2466）：内置音频播放器、ZIP 按文件夹浏览、网页/SVG 预览、视频播放。
4. **手机操控 Fast Lane 与参数化脚本回放/编辑**（#2459 等）：变动极大且仍处于高频修复期，风险偏高，建议等上游发版稳定后再跟进。

---

## 6. 待讨论确认的问题清单

请结合产品定位与发版节奏确认以下 5 项，确认后即可进入具体技术方案与实施拆分：

1. **范围微调**：第一梯队 5 组内是否有需要额外剔除或降级延后的子项？（例如：**工作区 GitHub PR 追踪**、**OpenAI ChatGPT 订阅渠道**、**远程保护性定位保活选项**、**DS Bot 中继**——这些是否对 Orb 目标用户都必要？）
2. **未发版项取舍**：第 5 节的「对话读图内联缩略图（#2589）」和「富文件预览（#2466）」是否保持延后，还是顺手带入？
3. **工程路线选择**：倾向 **方案 B（先升至 `v1.6.1` 底座 + 裁剪无关模块 + 叠回 Orb 定制）**，还是 **方案 A（保留 `0.1.8` 底座按 4 个里程碑分批移植）**？
4. **裁剪方式偏好**（若选方案 B）：对于不引入的模块（酒馆、创意工坊、伙伴重做、语音、声音触感），是彻底不引入源码（减包体积），还是保留代码仅关闭入口？
5. **发布与升级策略**：本次同步后，DSH Orb 是否规划作为一个大版本（如 `0.2.0` / `0.3.0`）发布？是否需要重新构建并分发新版 Android 内置 Linux 运行时包（`tawcroot` + 新 PRoot + `provider-discovery`）？
