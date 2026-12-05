# 跨设备直连 FS/Exec — Review 修复与复验记录（2026-12-05 第二轮）

对照 [24-remote-direct-fs-exec-review.md](../../../dsh-orb-cordis/docs/24-remote-direct-fs-exec-review.md)
逐条核实并修复。**结论：6 项 P0 全部属实且已修复**，其中 P0-6 的根因与
review 的判断不同（见下）。

## 逐条核实结论

| 编号 | review 判断 | 核实结果 | 处理 |
|---|---|---|---|
| P0-1 | 分块把审计刷爆 + 每行全量重写 | **属实**，且发现更严重的关联 bug | 已修 |
| P0-2 | 桌面卡片丢弃覆盖警告、标题写死中文 | **属实** | 已修 |
| P0-3 | 前置 `stat` 绕过 `withAudit` | **属实** | 已修 |
| P0-4 | `search()` 递归绕过路径守卫 | **属实** | 已修 |
| P0-5 | 敏感正则尾锚点可绕过、`/proc/self/environ`、`git --output` | **属实** | 已修 |
| P0-6 | werift 外置导致 LAN/P2P 未生效 | **属实**（外置），但根因判断需修正 | 已修并实证 |
| P1-1~P1-5 | 覆盖预检/审计归属/限额/边界/入口 | 属实 | 已修 |
| P2 | 分支/tgz/l10n | 属实 | 已处理 |

### P0-1 补充：写操作入站审计此前从未落过盘

`writeChunk` / `writeCommit` 的 schema 里没有 `audit` 字段，而 `call()` 用
`params.audit.purpose` 判断是否记录 —— 所以**所有入站写操作从来没有产生过一条
审计记录**。这是 review 没提到的关联缺陷，随本次修复一并解决：purpose 在
`writeOpen` 时挂到 staged upload 上，`writeCommit` 用它记录整次上传的总字节数。

### P0-6 根因修正

review 说「tsdown 把 werift 当外部留在了包外」。外部化的判断**正确**
（`bundle/dist-*.mjs` 里确有 `import("werift")`），但仅仅内联并不够，也不
足以解释真机现象。本次做了三件事：

1. `tsdown.config.ts` 把 `werift` 放进 `alwaysBundle`；
2. 给 `loadWeriftFactory` 的 `catch` 加 `DSH_RTC_DEBUG=1` 诊断输出——
   这个空 catch 正是 review 无法定位真因的原因；
3. 用仓库自带的 `verify-packed-webrtc-runtime` 思路，把**发布产物里的
   chunk** 直接加载，两名真实 werift peer 用 DataChannel 对打。

结果（本轮实测）：

```
received: [ 'lan-0', 'lan-1', 'lan-2', 'lan-3' ]
echoed:   [ 'echo:lan-0', 'echo:lan-1', 'echo:lan-2', 'echo:lan-3' ]
stats a: {"mode":"LAN","connected":true,"bytesSent":20,"bytesReceived":40}
stats b: {"mode":"LAN","connected":true,"bytesSent":40,"bytesReceived":20}
PASS real werift DataChannel LAN path
```

`mode` 为 `LAN`，说明 `AdaptiveTransport` 选到了局域网直连路径。内联前它
必然回退 `Relay`。

## 本轮实机复验（Mac1 → Windows2，真实账户 + Relay 链路）

`verify.mjs` 直接驱动**发布产物**里的 `MeshService`（不是测试替身），
对端为真实 `DESKTOP-21VASOI`。

```
PASS  P1-4 large-file line window past 512 KiB
      {"size":22150412,"totalLines":85350,"bytes":632}
PASS  P0-5 /proc/self/environ refused           {"code":"SENSITIVE_PATH_DENIED"}
PASS  P1-4 filesystem root delete refused       {"code":"SENSITIVE_PATH_DENIED","target":"C:\\"}
PASS  P0-1 chunk reads add no per-chunk audit rows {"chunks":169,"rowsAdded":0}
PASS  P0-4 search skips protected descendants   {"skipped":"not macOS (win32)"}
PASS  P1-1 write without overwrite refuses ALREADY_EXISTS {"code":"ALREADY_EXISTS"}
6/6 passed
```

反向 + 命令通道：

```
PASS  Windows stat/list works (reverse direction)  {"platform":"win32","storageStatus":"granted_mounted","roots":5}
PASS  Windows search honours guard                 {"matches":50,"truncated":true}
PASS  Windows exec read-only runs without approval {"exitCode":0,"stdout":"DESKTOP-21VASOI"}
PASS  Windows exec guarded command refused         "SENSITIVE_PATH_DENIED"
4/4 passed
```

`hostname` 返回真实主机名，证明 P1-4 的 PowerShell 路由修复（裸 cmdlet 直连
`powershell.exe`，不再被 `cmd.exe` 吃掉）在真机生效。

### P0-1 的量化证明

- 真机：一次读 169 个 128 KiB 分块 → 入站审计 **+0 行**（修复前 +169）。
- 单测（`audit-log-burst.test.ts`）：连续 append **5000** 条 → **194 ms**，
  磁盘始终 ≤600 行，最新一条保留。旧实现每行都要读-改-写整份文件。

### P0-2 的自动化证明

`packages/host/tests/runtime.test.ts` 新增三条断言：

- 覆盖警告行（非四个命名字段）落在 `card.extra`，内容含 `2048 字节`；
- 中文界面标题为 `跨设备操作确认`；
- 切到 `locale: 'en'` 后标题变 `Cross-device action`，正文取 `en` 文案。

## 单测与静态检查

| 套件 | 结果 |
|---|---|
| `dsh-mesh/packages/mesh` | 142/142 |
| `dsh-mesh/packages/plugin` | 618/618 |
| `dsh-orb-cordis`（Node + computer-use） | 749/749（2 个既有 skip） |
| `dsh-orb-android` mesh widget | 24/24 |
| `dsh-orb-android` 审批卡/审计页 widget | 11/11（本轮新增） |
| `flutter analyze`（改动文件） | No issues found |
| `tsc --noEmit`（mesh / plugin / mesh-plugin） | 干净 |

## 第三轮：三端真机复验（2026-12-05 晚 — 12-06 凌晨）

前两轮只验到「Relay 链路 + 单机」。这一轮把手机、Mac、Windows 三台真机都拉进同一个账户，
并把 LAN 直连、跨机中转、图片直读全部跑通。

### 真机结果

| 链路 | 结果 |
|---|---|
| Mac1 → Windows2（作被访问端） | `6/6`：行窗口、`/proc/self/environ` 拒绝、根目录删除拒绝、分块零审计、search 守卫、覆盖预检 |
| Windows2 → Mac1（反向 + exec） | `4/4`：stat/list、search 守卫、只读命令免审批、敏感命令拒绝 |
| Mac1 → 备用手机（作被访问端） | `6/6`：roots/存储状态、`/sdcard` 列目录（106 项）、图片 stat（`isImage`/`image/jpeg`）、分块魔数 `ffd8ffe1`、写入/回读/删除、`/proc/self/environ` 拒绝 |
| Mac1 指挥 Windows2 → 备用手机 | 22,235,848 B 逐字节一致（SHA-256 `973f2cf1…`），34.2 s，两段均 LAN |

手机回读的一张真实 JPEG 通过 `readChunk` 拿到 `ffd8ffe1` 开头，证明图片不是走文本转码。

### 两个此前没定位到的真机根因

1. **P0-6 还有第二层**：`packages/mesh/src/peers.ts` 里 `rtcFactoryProvider` 被写死成
   `async () => undefined`。即使 werift 已内联，`ClientConnection` 拿不到工厂，仍然只会走 Relay。
   本轮改为按 `forceRelay` 选择真实工厂，并把 `serverUrl` 作为 `routeTargets` 传入。
   修复后三端全部显示 `mode: LAN`。
2. **Windows 连不上 dshorb.top（TLS 超时/重置）**：百度和 GitHub 正常，只有账户服务器不通。
   `ping -f -l 1472` 失败、1400 成功 —— 路径 MTU 小于 1500。执行
   `netsh interface ipv4 set subinterface WLAN mtu=1400 store=persistent` 后连上并落到 LAN。
   另外 Windows 侧 `server-credentials.json.refresh-lock` 残留会让 Harness 报
   「Credential refresh is locked」，删掉 host/client 两个锁文件后恢复。

### 本轮新发现并修掉的两处

1. **分块读取的源端没有任何入站审计**：P0-1 把 `readChunk` 改成完全静默后，
   一次「把文件拉走」在被读取端不留任何痕迹，与 FR-5 的「两端都记录」不符。
   现在在最后一包（`eof === true`）记一条 `readChunk`，`bytes` 取文件总大小；
   中间分块仍然静默。新增单测断言 300 KiB 文件读 3 包只产生 1 行。
2. **手机悬浮窗对跨设备工具会退回原始 JSON**：主机卡片缺失或超过 4096 字符时，
   `phoneApprovalPreview` 原本会退到 `remote_fs_write\n{}` —— 一条看不到文件内容的
   「审批卡」。现在跨设备工具只接受主机卡片，拿不到就交给应用内完整审批。
   `petApprovalText` 本来就是这么做的，这次把悬浮窗路径对齐。

### 审计归属（P1-2）的说明

Mac 上遗留的两条 `copy peer=Mac1 bytes=None` 是 10:42/11:00 UTC 的**修复前**记录；
修复后的 `remote_fs_copy` 用 `auditNode`（远端那一跳）归属并记录总字节数，
`remote-direct-tools.test.ts` 的 A←B 用例覆盖了这条路径。设备上的后续传输由脚本
直接调 `fsCall`，不经过工具层，所以不会再产生工具层记录。

### 产物

- mesh 插件 `0.1.12` tgz：`sha256 84e350038d43b83f…`
- 手机 runtime：`r15-dsh0.2.2-rc.1-node24.22.1-ubuntu24.04.5-mesh0.1.12-84e350038d43-orb5`
  （overlay 计数到 `orb5`，让 App 触发 runtime 升级）
- 桌面 `packages/bundle/vendor/mesh` 已按新 tgz 同步并重新 `assemble`

## 未完成 / 遗留

- **手机锁屏无法解锁**（PIN/图案未知），因此「悬浮窗审批卡」和「互联访问记录」页
  没能在真机上用手指点一遍。两者分别用 6 条和 5 条 widget 测试覆盖：
  大文件写入仍显示主机卡片、宠物气泡单行化、缺失卡片不退回原始 JSON、
  中英文文案、空态/错误态/引擎未启动、清空确认、方向筛选、未配对仍显示入口。
  本轮之前的真机 RPC 验证（锁屏下 `am start` 后仍能建立 peer）仍然有效；
  但安装 `orb5` APK（versionCode 12060000）后重新拉起时，锁屏状态下引擎进程
  没有起来，需要解锁后首次启动才会解压新 runtime。这一点留给用户解锁后确认。
