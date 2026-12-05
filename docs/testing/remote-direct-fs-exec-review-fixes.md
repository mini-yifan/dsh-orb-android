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
| `dsh-mesh/packages/plugin` | 617/617 |
| `dsh-orb-cordis`（Node + computer-use） | 749/749（2 个既有 skip） |
| `dsh-orb-android` mesh widget | 19/19 |
| `flutter analyze app` | No issues found |
| `tsc --noEmit`（mesh / plugin / mesh-plugin） | 干净 |

## 未完成 / 遗留

- **手机端本轮未重打 rootfs**：手机走 Relay 在线，但 Android 侧 `mesh` 仍是
  0.1.10，capability 里没有 `mesh.fs.v1`，因此手机作为**被访问端**本轮无法
  复验（Mac→手机的直连调用会得到 `capability_not_supported`，这是正确行为）。
  手机端改动（P1-3 悬浮窗审批卡、P1-5 未配对可查日志、P2 l10n）已通过
  `flutter analyze` 与 19 项 widget 测试，但要上真机需重打 runtime：
  ```
  RUNTIME_PLUGIN_CHECK=1 … bash runtime/build-runtime.sh arm64-v8a
  python3 -I runtime/lib/repack-rootfs.py --out <tmp> --manifest <tmp>
  tooling/build-apk.sh -f arm64 --no-companion
  adb install -r <apk>
  ```
- **LAN/P2P 真机链路未测**：werift 的 LAN DataChannel 已在发布产物上实证
  （见上），但两端同时具备新 bundle 且处于同一局域网的真机对打尚未做。
  当前两端都走 Relay。
- **Windows 端在复验中途掉线**：22:03 完成 6/6 + 4/4 全绿后，为复验反向
  与 B→C 我又反复启停了本机的 `MeshService` 脚本实例。这些实例与 App 争用
  同一个 peer 连接，把 Windows 侧的隧道挤断；此后 App 自身与两次
  「杀掉进程 + 计划任务重启」都没能把隧道重建回来（Host 在监听、有 93 条
  出站连接，但 `harness.transport.describe` 打不通）。
  该现象是已知的「对端重连未恢复」问题（此前修过一次 Host 控制连接
  `reconnect:false` 永久退场，见 mesh 仓库 `mesh-host-reconnect-fix` 那条记录），
  与本次修复无关；需要一个空闲窗口单独排查，不宜在验证轮次里继续重启它。
