# Personal Agent Swarm (from the phone's perspective)

[中文](personal-agent-swarm.md)

> **About this doc**: A user-facing guide to how the DSH Orb Android app participates in the **Personal Agent Swarm** architecture — switches, permissions, privacy boundaries, and realistic walkthrough scenarios. Switch names come from the app's current localization files (`app/lib/l10n/parts/mesh_en.arb` and `mesh_zh.arb`) and the underlying engine code. Where early internal planning docs disagree with shipped code, the code wins.
>
> **Related repositories**:
> - Desktop floating-ball plugin `dsh-orb`: [mini-yifan/dsh-orb-cordis](https://github.com/mini-yifan/dsh-orb-cordis) (Swarm guide in that repo: `docs/27-personal-agent-swarm.md`, in Chinese)
> - Interconnect, Super Memory, backup/transfer engine and server: [mini-yifan/dsh-mesh](https://github.com/mini-yifan/dsh-mesh)
> - Website and downloads: [www.dshorb.top](https://www.dshorb.top/)

---

## 1. What role the phone plays in the swarm

The core idea of **Personal Agent Swarm** is:

> Make every device capable on its own first; then let them share cross-device memory, move files between each other, and operate each other; and when the primary machine goes offline, let an always-on machine keep going. Together the devices form swarm intelligence — one device that belongs to the agent itself.

In this swarm, the phone is **not** a passive remote control. It is an **equal peer (node)**:

1. **Capable standalone**: the app runs DeepSeek Harness (DSH) in a rootless Ubuntu + Node.js environment via proot on the phone itself (or connects to a remote host on a computer/server). It writes code, reports and slides, and — once you grant Phone control accessibility permission — reads the screen, taps and types to operate phone apps. Background tasks notify you when done.
2. **A pocket gossip relay for memory**: your phone is usually with you and online most often. Because memory sync is peer-to-peer among equals, the phone can act as a **multi-hop gossip relay** between a work PC it syncs with during the day and a home PC it syncs with at night — with **zero memory data stored on the server**.
3. **Senses and media library for mobile scenarios**: work photos in the camera roll, screenshots and files, plus on-device app capabilities, become reachable by authorized cross-device agents. And the phone's own **Remote control** panel turns the tables so you can operate your computer comfortably from the sofa or bed.

The interconnect and memory engine comes from [`@dsh-mesh/plugin`](https://github.com/mini-yifan/dsh-mesh) (core code in `packages/mesh`). It is built **into the app's local Linux runtime rootfs** and mounted by the bridge layer onto the `orb-phone` and phone-background presets — **you do not install an interconnect plugin separately from a plugin store**. Its version is pinned with the app runtime build and updates together with runtime upgrades.

---

## 2. Quick start: link phone and computer in three steps

### Step 1: Make sure each device works on its own

- **Computer**: install DeepSeek Harness desktop (or `dsh web`), and install and enable `dsh-orb` from the plugin page (for full swarm features, desktop plugin **0.4.0+** is recommended; macOS Apple Silicon / Intel and Windows x64). See the [desktop README](https://github.com/mini-yifan/dsh-orb-cordis).
- **Phone**: download the DSH Orb APK from the [website](https://www.dshorb.top/) or [GitHub Releases](https://github.com/mini-yifan/dsh-orb-android/releases/latest) (Android 8.0+ / arm64). Follow the first-run prompt to install the local runtime (keep ~2 GB free) and configure a model provider.

### Step 2: Join the same interconnect account on both devices

**On the phone** (page title `dsh-orb互联`):

1. Open **Mesh** in the side drawer, or the `dsh-orb互联` entry in the system Settings index.
2. At the top you will see the **Join Interconnect** card:
   - **Server address** (服务器地址): defaults to `https://dshorb.top` (with a hint that you can switch to another server). For a self-hosted server, type its `https://` origin.
   - Turn on **Join Interconnect**. A browser opens an authorization page automatically. **Sign in with your email** verification code (and the invite code if the server operator requires one for first-time registration) and approve. This phone joins your account.
   - If the browser fails to open the page, use **Copy link** (复制链接) or **Open browser again** and paste it into another browser.
3. **Connected indicator**: the status card shows **Connected** (`已加入互联`) and a subtitle with the server URL and an `online/total` peer count (`已连接 x/y`).

> **Self-hosted server without a web portal?** Use pairing strings. Generate an 8-character one-time pairing code (or `dshmesh://<host>/pair?v=1&code=…` URL) from the server's admin/pairing page, paste it into the pairing-string field and tap **Connect**, or scan the QR code. For self-signed HTTPS servers, the `fp` parameter in the pairing URL pins the server's public-key fingerprint (TLS pinning) so your device connects only to your server.

**On the computer**:

Open **Settings → Interconnect** (`dsh-orb互联`) in the main window (or right-click the ball → **Open interconnect**) and turn on **Join interconnect** to approve in the browser with email sign-in — using **the same account and server address** as on the phone.

### Step 3: Turn on file transfer, Super Memory, and backup

Scroll down on the phone's interconnect page to find three independent setting sections:

| Section title | Master switch | Suggested initial setup |
| :--- | :--- | :--- |
| **File Transfer** (`文件互传`) | **Enable file transfer** | **On** (engine default is on). Controls whether this phone receives quick-drop files. Leave receive folder blank for the default directory |
| **Cross-device Super Memory** (`跨端超级记忆`) | **Enable cross-device Super Memory** | **On** (engine enables it on pairing). Decide separately whether you want the encrypted mailbox below |
| **Memory-driven file backup** | **Enable task file backup** | **On if you have an always-on PC**, then pick it under **Backup device**. Without a target it shows `None (memory only)` — memory recorded, no files uploaded |

> **A note on default values**: in `MeshService`, completing pairing/account-link sets `memory.enabled` to `true` (`offlineMailboxEnabled` always `false`, `backup.enabled` always `false`, `dropEnabled` defaults to `true`). If you manually switch Super Memory off in the UI, your choice is persisted. The promo video shows explicitly turning switches on to walk viewers through the settings; the exact initial state you see on screen is what matters — turn on the ones you want.

---

## 3. Using each swarm feature on the phone

### 3.1 Cross-device Super Memory (one shared brain)

With **Enable cross-device Super Memory** on:

- **What gets recorded**: it focuses on work episodes from **floating-orb sessions** (including background sub-agents the ball spawns) — what task was done, which files were created or modified, and the outcome — using a `saveEpisode` value gate to keep trivial small talk ("hi", "thanks") out of your timeline. Long-term profile facts and preferences (`facts`, such as your name, occupation, or preferred slide style) are saved **only when you explicitly state them** or add them manually.
- **Corrections stick**: the distiller emits `add` / `update` fact actions with target IDs, so when you say "from now on use light minimal slides, not dark ones", it updates the stale fact in place rather than leaving contradictory entries side by side.
- **Cross-device sync and catch-up after offline**:
  - New memories are pushed immediately to all currently **online** devices over the end-to-end encrypted channel.
  - A device that was offline exchanges per-source **watermarks** with peers when it reconnects and pulls only the missing incremental OpLog entries — catching up automatically.
  - Want to force it now? Tap **Sync memories now** (立即同步记忆) on the interconnect page to reconcile immediately with online devices (and the encrypted mailbox if enabled).
- **Local recall adds no model round-trip**: before you send a message on the phone, the engine searches local SQLite (`super-memory.sqlite`) directly and assembles recent cross-device activity plus matched memories into prompt context — **no vector database and no extra retrieval LLM call**, so time-to-first-token stays fast. Injected memories are background context only: they **never** grant higher tool permissions or skip approvals.
- **Inside Super Memory** (tap **Open Super Memory** / `查看超级记忆本`):
  - **Persistent profile & habits** (常驻个人画像与习惯): facts like your name, preferred address, occupation and habits are injected on every turn; you can add, edit, or forget them.
  - **Cross-device work episodes**: all synced work episodes and project notes, with a summary line `N episodes · M facts` (已记录 N 条工作事件 · M 条长期偏好). Each item shows its source device and backup status badge (`Backed up to …` or `Memory only, not backed up`).
  - **Search and filters**: search by file name, event or preference; filter by All / Episodes / Facts & preferences (全部 / 工作事件 / 画像与偏好).
  - **Edit and true deletion across devices**: edit an entry to update it everywhere, or choose **Forget this memory**. Confirming syncs a deletion tombstone to every online device and permanently removes it — offline devices that reconnect later **cannot resurrect it**, and agents never read it again. If the entry has a backed-up file, a checkbox in the confirmation dialog lets you **also delete the file copy on the backup device** (unchecked by default — forgetting memory alone keeps files).
  - **Add manually**: add rules or facts like "Default to dark minimal slides for reports" or important file paths; saved entries sync to all online devices.

**Three privacy switches in the Super Memory section**:

1. **Offline encrypted mailbox (off by default)**:
   - Off means **0 bytes on the server** — the source code returns before making any server mailbox request when `offlineMailboxEnabled` is false.
   - On: only when a new memory **could not be delivered directly to some currently offline devices**, the sender encrypts just those incremental ops with the group Sync Key (**AES-256-GCM**) into tiny envelopes (max 256 KiB each) and uploads them to the server's pending queue.
   - The Sync Key is exchanged **only between your devices over Noise E2EE** (`mesh.memory.keyExchange`); **the server never has the key and cannot decrypt**. Each envelope is addressed to the specific undelivered recipients, and the server **physically deletes it from disk once all target recipients acknowledge it** (deleted on first and only recipient's ack in a single-recipient case), with a default **7-day TTL** (max 14 days) backstop.
   - **Never stores files**: mailbox envelopes carry encrypted text memory ops only — never photos, PPTs, or file attachments.
2. **Temporary incognito mode**: while on, the current conversation is neither written to Super Memory nor synced to other devices. Useful for private one-off conversations.
3. **Completely separate from companion-room memory**: Super Memory lives in its own `super-memory.sqlite` database, and the UI states it is independent of companion local memory (`伙伴小屋`). Companion memories are never synced to other computers, and Super Memory never pollutes them.

### 3.2 Memory-driven file backup (why offline handoff works)

The section **Memory-driven file backup** carries this principle in its footer: *when the origin computer is offline, the phone can route work precisely to the backup device using the backup records in memory; files without a backup are never blindly searched for on the backup machine.*

- **Enable and choose a target**: turn on **Enable task file backup**, tap **Backup device**, and pick a computer (e.g., your Windows cloud PC or home desktop). Choosing `None (memory only)` disables uploading.
- **When and how files back up**:
  - When the ball or sub-agents finish modifying files, a **deterministic background worker** outside the model loop (0 inference tokens) backs up touched files to the backup device;
  - You can also explicitly hand files over in conversation or backup requests (via the `backup_files` tool) — single files, multiple files, or folders (large folders get a safety pre-scan first).
  - **Verified receipts in memory**: a memory gains its "backed up to …" coordinate **only after** files arrive on the backup device and pass SHA-256 verification. If the backup machine is offline at that time, the memory honestly shows `仅记录记忆（未备份）` (memory only, not backed up). The usage footer shows per-file size cap and how many backups / MB are stored locally when this device receives backups.
- **Fast transfer engine**: LAN / P2P direct preferred (512 KiB chunks), falling back to Noise-encrypted relay (256 KiB chunks); concurrency window capped at 4 so chat never blocks; instant whole-file SHA-256 dedup, OOXML/ZIP and FastCDC block-level delta for PPT/Word, resumable staging, and smart gzip compression. With Smart Peek enabled, document titles/outlines/opening excerpts (≤260 chars) are extracted **purely locally in TypeScript with zero model tokens** and redacted before being saved into memory for phone search.

### 3.3 File Transfer on the phone (receiving drops and AI-driven transfers)

The **File Transfer** (`文件互传`) section has two settings:

- **Enable file transfer** (footer/hint: *turning this off stops the phone from receiving quick-drop files from other devices; AI chat file transfers are unaffected*):
  - On a computer, drag a file or folder onto the floating ball and click your phone in the device bar. Your phone receives the batch and shows a DSH system notification (`收到来自「Mac2」的文件` / file received from Mac2), with the saved location (`已保存在：…`) in the notification details.
  - On Android this switch governs **receiving** quick drops. To send a file *from* the phone, tell the AI in a chat — for example "send `/sdcard/Download/xxx.pdf` to my main computer's Desktop" — and the agent transfers it via `remote_fs_copy`.
- **Default receive folder**: shows where drops land (default on Android is under `/sdcard/Download/DSH-Go/mesh`). Tap it or the folder picker to change it (saved with a confirmation toast; leave empty and save, or tap **Reset to default**, to return to the default).
  - **Never overwrites**: incoming files whose names collide with existing files are automatically renamed with a numeric suffix.
  - **Fast and clean**: quick drops use 0 model tokens and never write to Super Memory, skip Office lock files (`~$*`) and OS junk (`.DS_Store`, etc.), refuse protected credential paths, and ask for confirmation at the sending end for huge batches (over 200 files or 500 MB).

> **Desktop ball vs. phone orb**: the "drag onto the ball → device transfer bar" gesture is a **desktop helper** interaction. The Android floating orb is for hold-to-talk, tap-to-type, status and bookmarks; incoming quick drops arrive in the background and surface via system notifications.

### 3.4 Dispatching tasks, remote chats, and the audit log

In the main device list on the interconnect page:

- **Inspect and continue remote chats**: expand an online device to list workspaces and chats with status badges (running / waiting for approval / waiting for answer / idle / failed, etc.; long lists fold behind `Show remaining N`). Open any chat to see reasoning, tool calls, results and replies; use the bottom composer to continue that remote conversation, answer approval/question cards right on your phone, or stop the current turn (`已停止这一轮`).
- **Start a new chat on a peer**: tap **New chat** (`新建对话`) on a target device/workspace to assign fresh work. Deliverables can be returned via `mesh_return_files`.
- **Computer → phone tasks**: a computer agent can use `device_agent` to run a task in the phone's background engine (background tasks notify you on completion), or use `remote_fs_*` directly on phone files.
- **What lets a PC read your phone's camera roll**: for a computer agent to read `/sdcard/DCIM` or Downloads on the phone, storage access must be granted to the engine on the phone. The underlying `remote_fs_roots` reports Android storage permission status and available common roots; without permission the agent is told permission is missing rather than guessing.
- **Interconnect access log** (entry: `互联访问记录` / `Interconnect access log`, shows up to 200 entries, clearable):
  - Tabs: All / This phone accessing other devices / Other devices accessing this phone;
  - Each row records time, peer device, task purpose, operation kind (read / write / transfer / manage / command), and outcome (success / failed / permission denied / user rejected);
  - **File contents are never stored** — only audit metadata, so you can always check "which computer touched what just now".

### 3.5 Remote control of a computer (trackpad / keyboard / voice / app launch)

Tap **Remote control** (`远程遥控`, `meshRemoteTouchpadOpen`) next to an online computer to use your phone as a wireless input device for that **Windows or Mac** machine:

- **Trackpad mode** (default):
  - **Gestures**: one-finger move, long-press drag, tap to click (toggleable), two-finger right-click or scroll, and three-finger gestures for windows and desktops — an in-app guide lists Windows (three-finger swipe up Task View, down Show Desktop, left/right switch windows) and macOS (swipe up Mission Control, down App Exposé, left/right switch Spaces) bindings.
  - **Feel**: **Trackpad settings** adjust pointer speed, scroll speed, natural scrolling, and tap-to-click.
- **Keyboard and shortcut bar**:
  - Switch to keyboard input and a shortcut strip stays pinned above the soft keyboard for Esc, undo, switch window, backspace, Enter, copy, paste, cut, select all, save, find, close tab/window, lock screen, Spotlight, etc.
  - **More shortcuts** lets you toggle modifiers (Shift / Ctrl / Alt / Cmd / Win; active modifiers highlight) and then tap a key to send the combination (with a confirmation toast).
- **Text and voice straight into the cursor**:
  - In keyboard mode, type and tap **Send** to insert text directly at the computer's cursor position.
  - Switch to voice mode for **Hold to talk, send to computer cursor**: hold, speak, release to transcribe and type (`正在聆听…` → `识别中…`), slide up to cancel. Short accidental taps report "hold too short".
- **Control the computer's floating ball**: the orb button can toggle/pin the computer's ball, insert a draft, or (via hold-to-talk) hand voice directly to the ball's agent (`已发送给悬浮球执行「…」`). If the computer's ball is not running, it tells you so.
- **Quick app launch**: scans software installed on the computer (including AI apps) and launches and focuses it remotely with one tap; corner placement of quick buttons is configurable.
- **Live link indicator**: shows the active transport in real time — **Direct (直连, P2P)**, **LAN (局域网)**, **TURN (穿透)** or **Relay (中转)** — so you know where latency comes from.
- **Clear error messages**: tells you when Accessibility permission is missing on the PC (authorize DeepSeek Harness), when the target plugin is too old to support remote input (upgrade the desktop plugin), when Windows blocks input because an administrator window is focused, or when the target computer is offline.

---

## 4. Privacy, encryption, and security model

### 4.1 Channel encryption: Noise IK end-to-end encryption

Remote sessions, file chunks, remote RPCs, remote input events, and online memory OpLog pushes are encrypted on device A and decrypted on device B using the fixed suite **`Noise_IK_25519_ChaChaPoly_SHA256`**:

- **X25519**: each device generates and stores its own identity private key locally (private keys never leave the device; the server stores public keys).
- **ChaCha20-Poly1305**: confidentiality and integrity on every message.
- **No downgrade by network path**: whether traffic travels over LAN, P2P, TURN, or a server's WebSocket Relay, it runs over the same Noise secure channel — over server relay the server merely forwards ciphertext it cannot read.

A connection must pass two layers of authorization:

1. **Account membership**: the server only allows non-revoked devices under the same account to connect;
2. **Local identity-key pinning**: devices pin each other's public keys locally; if a known device ID suddenly presents a different public key, the connection is rejected (`PEER_IDENTITY_MISMATCH`).

> **Trust boundary (plainly stated)**: at first pairing with a brand-new device, its public key is distributed via the server's account device list (first-connection automatic pinning under the same account, without manual fingerprint comparison). You must therefore trust the account/device management of the interconnect server you use. If you prefer not to trust a public server, you can self-host [`dsh-mesh`](https://github.com/mini-yifan/dsh-mesh). Self-signed `personal` deployments additionally pin the server's SPKI certificate fingerprint from the pairing URL so you never connect to an impostor host.

### 4.2 Memory data lifecycle and model calls

| Stage | Where data goes and how it is protected |
| :--- | :--- |
| **Prose summarization** | The origin device sends relevant turn snippets in a single lightweight model call (`llm.stream`, using your configured provider/model). On model failure it falls back to deterministic local rule-based distillation so memories are not lost. `redactSensitiveText` redacts credential-shaped secrets before storage. |
| **Backup receipts** | Written into memory deterministically by **worker code** after actual transfer and SHA-256 verification — never composed by an LLM. |
| **Local storage & recall** | Stored in `super-memory.sqlite` under the engine's local directory (`node:sqlite`, zero native add-ons). Recall before sending a message runs locally and makes **no model call**. |
| **Cross-device sync** | Online pushes use Noise IK channels. With the optional mailbox enabled, offline fallback envelopes use group Sync Key AES-256-GCM encryption — undecryptable by the server and deleted on acknowledgment. |
| **Deletion** | A tombstone OpLog syncs deletion everywhere and removes entries physically; you can optionally also delete backup file copies on the backup device. |
| **Incognito** | Bypasses both memory writes and sync for the conversation. |

### 4.3 Access guards and approvals

- **Hard credential denylist**: even an agent from another computer on your account cannot read or overwrite credential paths through cross-device file APIs — `RemoteFsGuard` blocks `.ssh`, `.gnupg`, `.aws`, `.npmrc`, `.dsh/auth*`, `/proc/*/environ`, plugin state directories, and symlink escapes.
- **Remote command approval**: when a computer agent calls `remote_exec` targeting the phone, only strict read-only allowlisted commands run without a confirmation card (still checked by `assertNotSensitiveCommand`); all other commands raise a cross-device command-execution confirmation card and only run if approved, recording the outcome in the audit log.
- **Agent permission model stays intact**: tasks dispatched via `device_agent` run inside the phone engine under that preset's own permission and approval rules — background memory text cannot elevate privileges.
- **Leave Interconnect**: `退出互联` (with confirmation `退出后这台手机将不再出现在其他设备的互联列表里。`) revokes this phone's identity on the server and stops other devices from seeing or calling it. `清空访问记录` clears local audit entries.

---

## 5. Walkthrough scenarios (and prerequisites)

### Scenario A: Shut the laptop, leave, and finish the job from your phone via a cloud PC

**Prerequisites**:
1. Main laptop, cloud PC, and phone are all on the same interconnect account and server, with desktop `dsh-orb` versions that support the swarm features;
2. Super Memory is enabled on both computers, the cloud PC is configured as a **backup device**, and the task files were **already backed up and verified** (memory carries a "backed up to cloud PC" receipt);
3. The laptop's last floating-ball turn has been distilled into memory (pure chat buffers a few turns / 15 seconds idle before distilling — for critical handoffs, tap **Sync memories now** before shutting the lid if possible).

**You say on your phone**: "Continue that PPT / proposal I was working on the main laptop and send me the finished result."

**What the agent actually does**: recalls recent cross-device episodes from Super Memory → sees the origin laptop is offline → finds verified backup receipts on the online cloud PC in memory → uses `device_agent` to continue editing the **backed-up copy** on the cloud PC → the cloud PC finishes, syncs updated memory with new receipts, and returns deliverables to your phone via the return-file channel.

### Scenario B: At home, ask the computer for a trip recap PPT using photos on the phone

**Prerequisites**: computer and phone are online on the same interconnect account; storage permission is granted on the phone; trip memories distilled during the trip have synced to the computer.

**You say to the desktop ball**: "Make a summary PPT of my recent trip — pull the photos from my phone's album."

**What the agent actually does**: recalls trip memories locally → checks reachable roots on the phone with `remote_fs_roots` → finds matching trip photos with `remote_fs_search` / `remote_fs_list` → pulls them to the computer with `remote_fs_copy` (omitting destination folder places them in the computer's default receive folder) → builds the deck with `code_agent`. It grounds every claim in real tool results and tells you plainly if some photos cannot be found.

---

## 6. Current boundaries (honest scope)

- **No desktop-style drag-to-send tray on Android**: dragging files onto the ball to open a device transfer bar is a **desktop** helper feature. The phone **receives** quick drops (system notifications + default receive folder); to send files from the phone, use AI chat tools or backup.
- **Remote control (trackpad/keyboard) targets computers**: the phone's `远程遥控` panel currently controls **Windows / Mac computers**. Controlling the phone's own screen uses the separate on-device **Phone control** accessibility feature.
- **No automatic v2 write-back or offline task queue yet**: edits made on a backup machine during handoff are not automatically written back to the origin laptop via a conflict-protection engine in this release, and there is no offline task queue that waits for an offline primary machine to wake up when no backup machine is online (both are future/planned items in early PRDs).
- **Android version numbers vs. desktop 0.4.0**: the "DSH Orb 0.4.0" promo name refers primarily to the desktop `dsh-orb` 0.4.0 release. The Android app versions independently (e.g., `0.2.x`). Capabilities depend on which `@dsh-mesh/plugin` build is bundled in the app runtime; cross-device features such as remote input or the encrypted mailbox require both ends' mesh plugins to support that protocol (the UI shows an upgrade hint such as `目标电脑的插件版本较旧` when the peer is too old).
- **Aggressive Android OEM background limits**: for reliable "PC dispatches to phone in background" and instant drop notifications, follow in-app background settings (`后台运行` — disable battery optimization, lock the app in recents). If the OS kills the app process completely, the phone appears offline until reopened, at which point watermarks catch memory up automatically.

---

## 7. License and credits

This repository's phone app is licensed under [AGPL-3.0](../LICENSE) (`sdk/` and `examples/` are MIT). The [`dsh-mesh`](https://github.com/mini-yifan/dsh-mesh) engine and server are MIT, derived from [`liguobao/ds-harness-remote`](https://github.com/liguobao/ds-harness-remote) by Liguo Bao (李国宝, MIT). The desktop plugin [`dsh-orb-cordis`](https://github.com/mini-yifan/dsh-orb-cordis) is MIT. Full third-party notices live in [THIRD_PARTY_NOTICES.md](../THIRD_PARTY_NOTICES.md).
