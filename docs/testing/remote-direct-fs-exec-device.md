# 跨设备直连 FS/Exec — 真机验证记录（2026-12-05）

## 环境
| 端 | 设备 | 平台 | 版本 | 传输 |
|---|---|---|---|---|
| A | Mac1（MacBook Air） | darwin arm64 | dsh-orb 0.3.1 + mesh 0.1.10（热更） | Relay（无 WebRTC 后端） |
| B | Windows2（DESKTOP-21VASOI） | win32 x64 | dsh-orb 0.3.1 + mesh 0.1.10（覆盖 dist/mesh） | Relay |
| C | 备用手机（OnePlus 7 Pro / GM1910） | Android 12 arm64 | dsh-orb 0.2.0 (12051848)，内置 runtime `mesh0.1.10-2b50d628f639-orb2` | 同账号在线 |

账号服务器：`https://dshorb.top`，三端同一账号，配对正常。

## 已通过（真实网络 + 真实文件系统）

### 1. Host 桥接层（本机，真实 RpcRouter）
16/16：能力位 `mesh.fs.v1`/`mesh.exec.v1`、roots、list、search（内容）、readText、
原子写（writeOpen 不落盘 → commit 落盘）、`ALREADY_EXISTS`、敏感路径、敏感命令、
真实 `git status`、64 KiB 截断、move、delete、入站审计、symlink 逃逸拦截。

### 2. Mac → Windows（真实跨设备）
12/12：roots（含盘符 C:/E:）、list(mtime desc)、覆盖守卫、overwrite 提交、
300 KiB 多分块往返、`hostname`、PowerShell 管道、超时终止、截断、
敏感路径/命令拦截、move+delete 清理。

### 3. 双向审计
- Windows 入站：`inbound fs_read/readChunk Mac1 ok 双机测试：分块读` — 来源设备取自 Noise 身份。
- Mac 出站：工具层 12 条，含 `user_allowed` / `user_rejected` / `auto_readonly`。
- HTTP：`GET /audit`（all/方向筛选 200）、非法 direction 400、`DELETE /audit` 清空。

### 4. 模型工具层（含审批）
- 只读 list/exec 免确认。
- 写入/覆盖 → 卡片含 任务/目标设备/操作/对象 + 原文件大小时间；允许后执行。
- 删除 → 用户拒绝 → `USER_REJECTED`，审计记 `user_rejected`，未执行。
- 拒绝不重试、不绕过。

### 5. Android 三态存储（FR-4）
- `GRANTED=0` → `ANDROID_STORAGE_PERMISSION_DENIED` + 中文提示
- `GRANTED=1,MOUNTED=0` → `ANDROID_STORAGE_RESTART_REQUIRED` + 重启提示
- 两者皆 1 → 放行；`/root/workspace` 不受存储门控

### 6. Mac 作为被访问端
roots/主目录/桌面最新文件/`sw_vers`/敏感路径拦截/入站审计均正常
→ 手机装新包后手机→Mac 方向可用同一 Host 代码。

## 本轮修复的真 bug
1. **Windows exec 丢失 stdout**：`detached: true` 让 .exe 子进程拿到独立控制台。
   改为 POSIX-only detached；Windows 超时用 `taskkill /T /F`。
2. **cmd 剥离 PowerShell 引号**：`powershell -Command "..."` 参数被 cmd 二次拆解。
   改为识别 powershell/pwsh 前缀后直连 spawn，并加引号感知 tokenizer。
3. **工具层向 `.strict()` schema 多传顶层 `purpose`**：导致 list/search/read/exec
   在所有设备上必然 `INVALID_MESSAGE`。已移除，并加回归测试。

### 7. 手机端（真机 GM1910，USB adb）

runtime 从 mesh 0.1.8 重打到 0.1.10（`repack-rootfs.py` 改包，Mac 本机约 20 分钟），
APK 用 `build-apk.sh -f arm64 --no-companion` 构建并 `install -r`。

- **手机 → Mac 只读**：悬浮球一句话直达，5.5 秒完成 3 次工具调用
  （`remote_fs_roots` → `remote_fs_list`），直接列出 Mac 桌面最新的
  `1205.png`、两份同项目 docx/pdf。Mac 端零后台会话。
- **手机 → Mac 写入**：确认卡片正确显示「任务 / 目标设备 / 操作 / 对象」，
  「允许本次」后 Mac 桌面落下 `phone-write-test.txt`（17 B，0600）。
- **拒绝路径**：点「拒绝」后文件未创建，工具返回 `USER_REJECTED`，
  悬浮球明确说不重试、不换路径。
- **Mac → 手机写入**：`/root/workspace/mac-to-phone.txt` 写入并读回一致；
  手机返回 `storageStatus: granted_mounted`（该机 targetSdk 28 走 legacy 权限，
  实际已授予）。`/sdcard/DCIM` 可列。
- **手机端「互联访问记录」**（新页面）：3 条出站（write/list/roots）+ 4 条入站
  （roots/writeOpen/readText/list，来源 Mac1），筛选「全部 / 本机访问其他设备 /
  其他设备访问本机」均正确，底部显示「共 N 条记录（最多显示 200 条）」。
- 双向审计：Mac 入站行 `peer=备用手机`（Noise 身份），手机入站行 `peer=Mac1`。
- 最终冒烟（含 mesh 状态护栏的 `-orb2` 重装后）：手机 2 秒列出 Mac 桌面，
  读到 `phone-write-test.txt`，并确认 `reject-test.txt` 不存在；Mac 入站日志
  ``19:29:56 fs_read/list peer=备用手机 "smoke test"``。

## 已知限制
- **LAN/P2P 未生效**：桌面 profile 由 Electron 独占管理（`dsh plugin add` 被拒），
  安装内没有 `werift`/`@roamhq/wrtc`，`AdaptiveTransport` 回退 Relay。
  代码侧 `forceRelay` 已按配置透传（默认 false），缺的是运行时的 WebRTC 依赖。
- 手机端需重打 rootfs（mesh 0.1.8 → 0.1.10）并重装 APK 才能测新工具；
  `repack-rootfs.py` 在本机约 40+ 分钟（33800 成员，xz 单线程）。
