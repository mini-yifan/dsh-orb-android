<p align="center">
  <b>简体中文</b> · <a href="README.en.md">English</a>
</p>

<h1 align="center">DSH Orb</h1>

<p align="center">
  把 DeepSeek Harness 装进口袋：让手机、电脑与云电脑组成你的个人 AI 蜂群（Personal Agent Swarm）。
</p>

<p align="center">
  <a href="https://www.dshorb.top/"><img alt="官网" src="https://img.shields.io/badge/%E5%AE%98%E7%BD%91-www.dshorb.top-4B67B4?style=flat-square&labelColor=2B3245"></a>
  <a href="https://github.com/mini-yifan/dsh-orb-android/releases/latest"><img alt="Android 8+" src="https://img.shields.io/badge/Android-8%2B-4B67B4?style=flat-square&logo=android&logoColor=white&labelColor=2B3245"></a>
  <a href="LICENSE"><img alt="许可证 AGPL-3.0" src="https://img.shields.io/badge/%E8%AE%B8%E5%8F%AF%E8%AF%81-AGPL--3.0-4B67B4?style=flat-square&labelColor=2B3245"></a>
</p>

<br>

## 这是什么

DSH Orb 是一个围绕 [DeepSeek Harness](https://github.com/deepseek-ai/deepseek-harness) 的小生态，由三部分组成：

| 部分 | 说明 |
| --- | --- |
| **手机 App**（本仓库） | Android 上直接运行 DSH 引擎，也能连接电脑或服务器上的 DSH；带悬浮球、手机操控、语音、书签和后台模式 |
| **桌面悬浮球插件** | 给 DeepSeek Harness 桌面端的 `dsh-orb` 插件（源码在 [dsh-orb-cordis](https://github.com/mini-yifan/dsh-orb-cordis)），在插件页输入 `dsh-orb` 即可安装（需要 dsh ≥ 0.1.7-rc.2；跨端记忆、备份与远程遥控建议桌面端 ≥ 0.4.0） |
| **互联（个人 AI 蜂群）** | 多台电脑、手机加入同一个互联账号（默认 `dshorb.top`），组成 **Personal Agent Swarm · 个人 AI 蜂群**：共享跨端超级记忆、互传文件、互相派任务与远程操控，原机离线时还能按备份记录接力 |

本仓库是 Android App 的源码，App 的互联与记忆能力由内置的 `@dsh-mesh/plugin`（源码在 [dsh-mesh](https://github.com/mini-yifan/dsh-mesh)）提供。桌面插件是独立项目，安装方式见下。蜂群的完整架构与手机端使用说明见 **[个人 AI 蜂群专题文档](docs/personal-agent-swarm.md)**。

<br>

## 下载与安装

**推荐从官网下载**：[www.dshorb.top](https://www.dshorb.top/) 首页的「下载安装包」直接给出最新的 APK，和 App 内「检查更新」读取同一份清单，发版后自动跟进。

备用入口是 [GitHub Releases](https://github.com/mini-yifan/dsh-orb-android/releases/latest)，下载 `dsh-orb-<版本>-arm64.apk`。

- 当前**只有 Android 版本**：Android 8.0（API 26）及以上，官方发布只提供 arm64 包。iOS 和鸿蒙版本在计划中。
- 官网页面列出安装包的 SHA-256；应用内更新下载完会与清单核对，安装由系统 PackageInstaller 完成。
- 如果手机上装过签名不同的早期测试包，不能直接覆盖安装，需要先卸载旧版；卸载会清空对话、Linux 环境和设置。
- 首次在本机运行要先下载运行环境，按 App 提示预留空间；只连电脑或服务器上的 DSH 可以不装。

### 桌面插件

在 DeepSeek Harness 桌面端的**插件页输入 `dsh-orb`**，按提示安装即可。要求 dsh ≥ 0.1.7-rc.2，支持 macOS（Apple Silicon / Intel）与 Windows x64；装好后桌面会出现悬浮球，用来唤起对话、语音和快捷键。插件源码在 [dsh-orb-cordis](https://github.com/mini-yifan/dsh-orb-cordis)。

### 应用内更新

App 启动时每天检查一次，也可以在设置里手动检查。更新清单由本项目自托管；安装包优先从 GitHub Releases 经加速镜像下载，镜像不可用时回退到自托管源，全部下载完成并校验 SHA-256 后才交给系统安装。

<br>

## 可以做什么

- **本机运行**：在 App 内安装 Ubuntu、Node.js 与 DSH 运行环境，无需 Root 或另装 Termux。
- **互联与远程**：通过 `dshorb.top` 互联多台设备，或用 SSH / [DSHarness Remote](https://github.com/liguobao/ds-harness-remote) 连接电脑、服务器上的 DSH。
- **悬浮球**：长按说话、单击打字，长条常驻显示状态，书签镜像桌面插件的快捷入口；可以跟随到其他 App 上方。
- **后台模式**：派到手机上的任务在后台执行，完成后用通知把结果带回来。
- **手机操控**：在你开启权限后，让本机引擎读取屏幕、点按和输入；确认方式三档可选，随时可以停止。
- **聊天与工具**：切换模型，发送图片和文件，使用语音输入，处理工具审批和提问；生成中可以插话或排队；支持聊天界面与网页模式切换。
- **插件界面**：使用适配 DSH Orb 的原生工具卡、表单和面板；仓库提供 SDK、教程和示例。
- **分享与外观**：分享、导出和回放对话，调整主题、图标和桌宠。

功能随主机和连接方式不同。DSHarness Remote 当前只支持图片附件，不能在 App 内打开网页版，插件管理限于开关，且不支持 DS Bot 和对话日志导出。详见[使用说明](docs/guide/README.md)。

<br>

## 个人 AI 蜂群（Personal Agent Swarm）

单独用是助手，连起来是蜂群。当你把这台 App 装到手机/平板上、把 `dsh-orb` 插件装到电脑上（包括一台 7×24 小时常在线的云电脑），并让它们加入同一个互联账号，就组成了 **Personal Agent Swarm（个人 AI 蜂群）**：**多台设备共享记忆、互相协作、离线接力**——你在手机上新开一句「继续刚才的工作」，它知道电脑刚才干到哪，也知道去哪里接着干完发回你手机。

### 在手机上开启

1. 打开侧边栏的**「互联」**（或设置里的 `dsh-orb互联` 入口，页面标题为 `dsh-orb互联`）。
2. 在「加入互联」里打开开关，App 会自动用浏览器打开授权页——用**邮箱登录**并点击同意授权，这台手机就加入了你的互联账号（默认服务器 `https://dshorb.top`，也可以改为自建 `dsh-mesh` 服务器；没有门户的自建服务器也可粘贴 `dshmesh://…` 配对串连接）。
3. 回到互联页的设置区域，按需打开：
   - **文件互传**：「开启文件互传」（决定本机是否接收其他设备发来的快传文件）；
   - **跨端超级记忆**：「开启跨端超级记忆」；
   - **文件备份**：「开启任务文件备份」，并在「指定备份设备」里选一台常在线电脑（如云电脑）。
4. 电脑端对应操作在主窗口「设置 → dsh-orb互联」（开启「加入互联」「开启文件互传」「开启跨端超级记忆」，需要备份接力时开启「开启任务文件备份」并保存备份设置），详见[桌面插件 README](https://github.com/mini-yifan/dsh-orb-cordis)。

### 连上之后手机能做什么

- **跨端超级记忆（共享同一颗大脑）**
  - **自动记、同步记**：开启后聚焦记录悬浮球模式（含后台子 Agent）的工作事件并过滤琐碎闲聊；长期画像与习惯仅在你明确说出时保存。任意一台设备的 Agent 做完事，记忆会端到端加密同步给其他在线设备；某台设备当时下线了，重新上线后自动对账补齐（互联页也可手动点「立即同步记忆」）。
  - **超级记忆本**：点「查看超级记忆本」进入独立页面（「超级记忆本」），上面是**常驻个人画像与习惯**（记住你的名字、称呼、职业与习惯），下面是**跨端工作记录**。支持关键词搜索、筛选「工作事件 / 画像与偏好」、手动添加一条记忆、修改内容，以及「忘掉这条记忆」——确认后通过墓碑标记同步到账号下所有设备并彻底删除，还可勾选同时删除备份设备上的对应文件副本。
  - **默认服务器 0 落盘**：记忆同步全程通过设备群密钥端到端加密，**默认不在服务器保存任何记忆数据**。没有常开电脑时可手动打开「离线加密暂存信箱（默认关闭）」：服务器只短期暂存它无法解密的密文包，其他设备上线拉取签收后立即物理删除（默认 7 天过期兜底），**绝不存文件**。
  - **临时无痕模式与隔离**：打开「临时无痕模式」后，当前对话不写入超级记忆也不同步给其他设备。超级记忆与情感陪伴用的「伙伴小屋」本地记忆完全独立，互不影响。

- **记忆驱动的文件备份与离线接力**
  - 开启「记忆驱动的文件备份」并指定「备份设备」后，悬浮球改完文件或你主动托付备份时，文件会高速加密备份到那台设备，并把**经过校验的真实回执**写进记忆；备份时对方不在线会如实标记为未备份。
  - 主力电脑关机或带出门后，你在手机上让 Agent 继续之前的工作，它能**凭记忆里的备份记录精准调度备份电脑接着干**，而不是去网盘瞎找。反过来，记忆里没有备份副本时它也会直说原机离线，绝不盲目翻找备份机。

- **文件互传与跨端取材**
  - **收快传**：电脑端把文件或文件夹拖到悬浮球上点你的手机，手机会弹出系统通知（`收到来自「…」的文件`），自动保存到「默认接收文件路径」（可在「文件互传」里点「选择文件夹」修改，同名自动重命名不覆盖）。关闭「开启文件互传」后不再接收快传，但 AI 对话里的文件传输不受影响。
  - **让电脑来取相册工作留痕**：在手机授权存储访问后，电脑的 Agent 可以通过跨端文件工具浏览和读取手机相册（如 `/sdcard/DCIM`）、截图或文档目录，把出差拍的照片拉回电脑汇总成 PPT——不需要你手动一张张发。
  - **访问留痕可查**：互联页的「互联访问记录」（`Interconnect access log`）按「本机访问其他设备 / 其他设备访问本机」记录时间、设备、任务目的、操作和结果，**不保存文件内容**。

- **互相派任务与远程会话**
  - 在互联页的设备列表里点开任意在线设备，可以按工作区查看对方的对话列表、点开任意对话看实时思考/工具调用/回复，继续输入指令、处理审批问题或停止当前这一轮；也可以「新建对话」直接派一台干净的任务给那台电脑。
  - 电脑上也能反过来把任务派到这台手机的后台执行（完成后结果和产物文件回到发起端）。手机端「远程遥控」入口旁的悬浮球按钮还能直接把话发给电脑上的悬浮球 Agent。

- **远程遥控电脑（把手机变成电脑的触控板、键盘与麦克风）**
  - 在互联页选中一台在线 Windows / Mac 电脑旁的「远程遥控」（`Remote control`）按钮进入：
    - **触控板手势**：单指移动/长按拖动、轻点左键、双指右键/滚动、三指手势（Windows 多任务/显示桌面/切窗口，macOS 调度中心/切换桌面等），支持调指针速度、滚轮速度、自然滚动和轻点点击；
    - **键盘与快捷键**：常用编辑与窗口快捷键（Esc、撤销、切窗、复制粘贴、锁屏等）以及自选修饰键组合的自定义组合键；
    - **打字与语音直达电脑光标**：输入文字直接打进电脑当前输入位置，或「按住说话」松开后把识别出的文字发送到电脑光标处（上滑可取消）；
    - **快捷启动与悬浮球联动**：自动扫描并一键启动电脑上的软件；远程展开电脑悬浮球、把语音直接交给电脑悬浮球执行。
    - 面板实时显示当前连接走的是**直连 / 局域网 / 中转 / 穿透**。电脑端需授予「辅助功能」权限；Windows 上焦点为管理员权限窗口时系统可能拦截模拟键鼠。

### 典型场景

- **出门接力**：主力电脑干到一半关机出门，掏出手机开一个新对话说「继续刚才的工作」——它凭共享记忆知道进度，自动找你的常在线云电脑（备份/接力机）接着干完并把结果发回手机。
- **出差总结**：回家打开电脑让它「做之前出差的总结 PPT」，不用交代背景——它从超级记忆里知道出差干了什么，直接从你手机相册里拉回工作留痕照片，汇总成完整的 PPT。
- **顺手一拖**：任何设备之间要传文件，不用微信/网盘中转；电脑上往悬浮球上一拖，手机或另一台电脑秒收。更多细节与路线图说明见 **[docs/personal-agent-swarm.md](docs/personal-agent-swarm.md)**。

<br>

## 数据与权限

模型请求会发送给你配置的模型提供方。开启手机操控后，任务需要的屏幕文字可能发送给模型，支持看图的模型也可能收到截图；请先阅读 App 的权限说明。

「发送匿名使用统计」默认开启，可在首次引导或「设置 → 隐私与分享」关闭。采集范围和关闭后的处理见[常见问题](docs/guide/zh/11-faq.md)。分享内容前请检查预览；收到链接或文件的人可以保存其中的内容。

开启「互联」与「跨端超级记忆」后，跨端记忆与设备间业务通信使用 Noise 端到端加密（密文信箱为设备群密钥 AES-256-GCM 加密），默认服务器不存记忆；提炼文字摘要时会把相关片段按你当前的模型配置发给模型提供方做一次轻量摘要（模型异常时回退到本地规则提炼，入库前会做敏感信息脱敏）。跨设备读取本机文件/相册需要你在手机上授予存储权限；跨端文件、命令等直连操作会在本机留下不含文件内容的「互联访问记录」。退出互联会停止出现在其他设备的互联列表中。

## 风险提示

DSH Orb 是社区开发的非官方项目，与 DeepSeek 无关联，也不代表 DeepSeek。

- **AI 并非万无一失**：回答、代码和操作可能出错，也可能被网页、消息或文件中的恶意指令误导。请核验重要结果；医疗、法律、投资等高风险决策不应仅依赖 AI 输出。
- **工具会产生真实影响**：本机或远程主机上的命令、文件修改及手机操控可能导致数据丢失、隐私泄露、账号、资金或设备损失。免确认、放宽应用规则或解除限制会减少保护；建议保留默认保护，只授予必要权限。
- **第三方服务与费用**：模型、远程主机和插件等按各自条款运行；相关数据处理、服务可用性和费用取决于你选择的服务与配置。本机运行不等于模型离线。
- **无担保与责任范围**：在适用法律允许的范围内，本软件按「现状」提供，不保证准确性、持续可用性或满足特定用途；相关无担保及责任限制见 [LICENSE](LICENSE) 第 15–17 条。

<br>

## 从源码构建

以下流程面向 **Linux x86_64**。工具链脚本默认安装 JDK 17、Flutter 3.47.7 和 Android SDK/NDK；App 要求 Dart `^3.13.5`。准备 Bash、Git、curl、tar、unzip、xz、Python 3、zstd、file 和常见 GNU 命令；重新解析 Ubuntu 软件包锁时还需要 gpgv。

```bash
git clone https://github.com/mini-yifan/dsh-orb-android.git
cd dsh-orb-android

bash tooling/setup-toolchain.sh
source tooling/env.sh
flutter --version
java -version

bash runtime/build-runtime.sh arm64-v8a
DSH_BETA_TOKEN_FILE= bash tooling/build-apk.sh -f arm64 --keep-daemon
```

产物为 `app/build/app/outputs/flutter-apk/app-arm64-release.apk`。运行时构建使用仓库固定的版本与校验信息，并需要联网下载依赖。`--keep-daemon` 保留 Gradle daemon，适合同时开发其他 Android 项目的环境。

构建 x86_64 包时，先生成对应运行时：

```bash
bash runtime/build-runtime.sh x86_64
DSH_BETA_TOKEN_FILE= bash tooling/build-apk.sh -f x64 --keep-daemon
```

未配置 `app/android/key.properties` 时，本地 release 构建使用 debug 签名，不能覆盖不同签名的官方安装包。发布签名与密钥文件不要提交到仓库。

只查看 APK 构建命令，可运行：

```bash
DSH_BETA_TOKEN_FILE= bash tooling/build-apk.sh --dry-run -f all
```

发版约定、签名和更新清单见 [docs/release.md](docs/release.md)。

## 目录

| 路径 | 内容 |
| --- | --- |
| `app/` | Flutter 界面与 Android Kotlin 平台实现 |
| `packages/dsh_client/` | DSH Web API 的 Dart 客户端 |
| `packages/dsh_remote/` | DSH Remote 的 Dart 客户端 |
| `runtime/` | Linux 运行时打包、引擎补丁与 App 桥接 |
| `sdk/plugin-kit/` | 原生插件作者工具包；在仓库中使用，未发布到 npm |
| `examples/plugins/` | 插件示例 |
| `docs/guide/`、`docs/plugins/` | 用户指南与插件开发文档 |
| `tooling/` | 工具链、APK 构建、发布与诊断脚本 |
| `site/share/` | 对话分享页的浏览器端 |

## 参与贡献

问题反馈和改进建议请提交到本仓库的 [Issues](https://github.com/mini-yifan/dsh-orb-android/issues)。本仓库**暂不接受外部 Pull Request**，细节见 [CONTRIBUTING.md](CONTRIBUTING.md)。插件作者可以从[插件教程](docs/plugins/README.md)和 [SDK](sdk/plugin-kit/README.md) 开始。

安全问题请按 [SECURITY.md](SECURITY.md) 私密报告，不要在公开 Issue 中提交漏洞细节或凭据。

## 许可证与致谢

本仓库以 [AGPL-3.0](LICENSE) 发布；`sdk/` 和 `examples/` 为 **MIT**。第三方代码和素材以各自声明为准，具体来源和条款见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。

- [DeepSeek Harness](https://github.com/deepseek-ai/deepseek-harness)：DSH Orb 运行和连接的就是它。
- [DSH Go](https://github.com/ccch1mneyyy/dsh-go)（作者 [ccch1mneyyy](https://github.com/ccch1mneyyy)）：本 App 的上游项目，AGPL-3.0 衍生自它。上游的名称、标识和 Deepy、鲸娘素材不在 AGPL 授权范围内，见 [ASSETS.md](ASSETS.md)。
- [DSH-TUI](https://github.com/ccch1mneyyy/dsh-TUI)：吉祥物 Deepy 小鲸鱼和鲸娘来自这里，随 App 分发已获授权。
- [ds-harness-remote](https://github.com/liguobao/ds-harness-remote)：远程连接参考了它的项目和服务器，感谢作者李国宝；多设备互联与超级记忆底座 [dsh-mesh](https://github.com/mini-yifan/dsh-mesh) 同样基于其协议与运行时二次开发。

DSH Orb 使用自己的名称；App 当前的启动图标与桌宠形象来自上游 DSH Go / DSH-TUI 的素材，不在 AGPL 授权范围内，授权条件见 [ASSETS.md](ASSETS.md)。

<p align="center"><sub>DSH Orb 是社区开发的非官方客户端，与 DeepSeek 没有关联，也不代表 DeepSeek。DeepSeek 名称与标识归其所有者所有。</sub></p>
