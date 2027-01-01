<p align="center">
  <a href="README.md">简体中文</a> · <b>English</b>
</p>

<h1 align="center">DSH Orb</h1>

<p align="center">
  DeepSeek Harness in your pocket: turn your phones, computers, and cloud PCs into a Personal Agent Swarm.
</p>

<p align="center">
  <a href="https://www.dshorb.top/"><img alt="Website" src="https://img.shields.io/badge/website-www.dshorb.top-4B67B4?style=flat-square&labelColor=2B3245"></a>
  <a href="https://github.com/mini-yifan/dsh-orb-android/releases/latest"><img alt="Android 8+" src="https://img.shields.io/badge/Android-8%2B-4B67B4?style=flat-square&logo=android&logoColor=white&labelColor=2B3245"></a>
  <a href="LICENSE"><img alt="License AGPL-3.0" src="https://img.shields.io/badge/license-AGPL--3.0-4B67B4?style=flat-square&labelColor=2B3245"></a>
</p>

<br>

## What this is

DSH Orb is a small ecosystem around [DeepSeek Harness](https://github.com/deepseek-ai/deepseek-harness), made of three parts:

| Part | What it does |
| --- | --- |
| **Android app** (this repository) | Runs the DSH engine on the phone, or connects to DSH on a computer or server; adds a floating orb, phone control, voice, bookmarks and a background mode |
| **Desktop orb plugin** | A `dsh-orb` plugin for DeepSeek Harness desktop (source in [dsh-orb-cordis](https://github.com/mini-yifan/dsh-orb-cordis)); type `dsh-orb` on the plugin page to install it (requires dsh ≥ 0.1.7-rc.2; cross-device Super Memory, backup and remote control are best with desktop ≥ 0.4.0) |
| **Interconnect (Personal Agent Swarm)** | Multiple computers and phones join the same interconnect account (default `dshorb.top`) to form a **Personal Agent Swarm**: shared cross-device Super Memory, file transfer, cross-device tasks and remote control, plus backup-based offline handoff |

This repository holds the Android app. The app's interconnect and memory features are powered by the bundled `@dsh-mesh/plugin` (source in [dsh-mesh](https://github.com/mini-yifan/dsh-mesh)). The desktop plugin is a separate project; see below for how to install it. For the full swarm architecture and phone-side guide, see **[docs/personal-agent-swarm.en.md](docs/personal-agent-swarm.en.md)** ([中文](docs/personal-agent-swarm.md)).

<br>

## Download and install

**Get it from the website**: the "download" button on [www.dshorb.top](https://www.dshorb.top/) serves the latest APK directly. It reads the same manifest as the in-app update check, so it follows every release.

Alternatively, use [GitHub Releases](https://github.com/mini-yifan/dsh-orb-android/releases/latest) and download `dsh-orb-<version>-arm64.apk`.

- **Android only for now**: Android 8.0 (API 26) or later, arm64 builds only. iOS and HarmonyOS versions are planned.
- The website lists the APK's SHA-256; the in-app updater verifies the download against the manifest before installation goes through Android's PackageInstaller.
- If an earlier test build with a different signature is installed, it cannot be updated in place: uninstall it first, which erases chats, the Linux environment and settings.
- Running DSH on the phone needs a one-time runtime download; keep the free space the app asks for. If you only connect to a remote host, you can skip it.

### Desktop plugin

On DeepSeek Harness desktop, open the **plugin page and type `dsh-orb`**, then follow the prompt. It requires dsh ≥ 0.1.7-rc.2 and runs on macOS (Apple Silicon / Intel) and Windows x64; the desktop orb appears once installed and gives you quick chat, voice and shortcuts. The plugin source lives in [dsh-orb-cordis](https://github.com/mini-yifan/dsh-orb-cordis).

### In-app updates

The app checks once a day on startup, and you can check manually in Settings. The manifest is self-hosted; the APK is downloaded from GitHub Releases through accelerator mirrors first, falls back to the self-hosted copy when every mirror fails, and is only handed to the system installer after SHA-256 verification.

<br>

## What it can do

- **Run locally**: install Ubuntu, Node.js and the DSH runtime inside the app — no root and no separate Termux.
- **Interconnect and remote**: link several devices through `dshorb.top`, or use SSH / [DSHarness Remote](https://github.com/liguobao/ds-harness-remote) to reach DSH on a computer or server.
- **Floating orb**: hold to talk, tap to type, keep a status strip on screen, and mirror desktop-plugin shortcuts as bookmarks; it can follow you above other apps.
- **Background mode**: tasks dispatched to the phone run in the background and report back through notifications.
- **Phone control**: with permissions you grant, the local engine can read the screen, tap and type; three confirmation modes, and you can stop it at any time.
- **Chat and tools**: switch models, send images and files, use voice input, handle tool approvals and questions; steer or queue messages while a reply is being generated; switch between the native chat and web mode.
- **Plugin UI**: native tool cards, forms and panels from plugins adapted for DSH Orb; the repository ships an SDK, guides and examples.
- **Sharing and appearance**: share, export and replay chats; adjust themes, icons and pets.

Features depend on the host and connection type. DSHarness Remote supports image attachments only, cannot open Web mode inside the app, limits plugin management to on/off, and does not support DS Bot or chat-log export. See the [user guide](docs/guide/README.md).

<br>

## Personal Agent Swarm

Each device is an assistant on its own; together they form a swarm. Install this app on your phones and tablets, install the `dsh-orb` plugin on your computers (including an always-on cloud PC), and join them to the same interconnect account — you now have a **Personal Agent Swarm**: **multiple devices sharing memory, cooperating, and handing off work when another machine goes offline**. Start a new chat on your phone with "continue the work we just did" and the agent knows where your computer left off and where to go to finish it and send the result back to your phone.

### Setting it up on the phone

1. Open **Mesh** in the side drawer (or the `dsh-orb互联` entry in Settings; the page title is `dsh-orb互联`).
2. In **Join Interconnect**, turn on the switch. The app opens an authorization page in your browser — **sign in with your email** and approve, and this phone joins your interconnect account (default server `https://dshorb.top`; you can also enter a self-hosted `dsh-mesh` server URL, or paste a `dshmesh://…` pairing string on self-hosted servers without a web portal).
3. Back on the interconnect page, enable the switches you want in settings:
   - **File Transfer**: turn on **Enable file transfer** (controls whether this phone receives quick-drop files from other devices);
   - **Cross-device Super Memory**: turn on **Enable cross-device Super Memory**;
   - **Memory-driven file backup**: turn on **Enable task file backup** and pick an often-online computer under **Backup device** (such as a cloud PC).
4. On the computer, do the matching setup under **Settings → Interconnect** (`dsh-orb互联`): enable **Join interconnect**, **Enable file transfer** and **Enable cross-device Super Memory**, and turn on **Enable task file backup** with **Save backup settings** if you want backup handoff. See the [desktop plugin README](https://github.com/mini-yifan/dsh-orb-cordis).

### What you can do once connected

- **Cross-device Super Memory (one shared brain)**
  - **Automatic capture and sync**: once enabled, it focuses on work episodes from floating-orb sessions (including background sub-agents) and filters out trivial small talk; long-term profile facts and preferences are saved only when you explicitly state them. When an agent on any device finishes work, memories sync end-to-end encrypted to other online devices. A device that was offline catches up automatically when it comes back online (you can also tap **Sync memories now** on the interconnect page).
  - **Super Memory book**: tap **Open Super Memory** to open the dedicated memory page. The top section holds **persistent profile and habits** (your name, preferred form of address, occupation and habits); below are **cross-device work episodes**. You can search by keyword, filter between work episodes and profile/preferences, add an entry manually, edit one, or choose **Forget this memory** — forgetting syncs a tombstone to every device on the account and permanently deletes it, with an optional checkbox to also delete the corresponding file copy on the backup device.
  - **Zero memory storage on the server by default**: cross-device sync is end-to-end encrypted with your device-group key, and **by default no memory data is stored on the server**. If you do not keep an always-on computer, you can opt in to the **Offline encrypted mailbox (off by default)**: the server only holds ciphertext envelopes it cannot decrypt, and physically deletes each envelope as soon as offline devices pull and acknowledge it (with a default 7-day expiry backstop). **It never stores files.**
  - **Temporary incognito mode and isolation**: turn on **Temporary incognito mode** and the current conversation is neither written to Super Memory nor synced to other devices. Super Memory is completely independent of the companion-room local memory used for companionship, and never mixes with it.

- **Memory-driven file backup and offline handoff**
  - Once you enable **Enable task file backup** under **Memory-driven file backup** and choose a **Backup device**, files edited by the floating orb — or files you explicitly hand over — are backed up to that device over a fast encrypted transfer, and the **verified receipt** is recorded in memory. If the backup target is offline at that moment, the memory honestly records the file as not backed up.
  - When your primary computer is shut down or left at home, asking the agent on your phone to continue an earlier task lets it **route work precisely to the backup computer based on recorded backup receipts**, rather than hunting around a cloud drive. Conversely, when memory has no backup copy recorded, it tells you plainly that the origin machine is offline — it never rummages blindly through the backup machine.

- **File transfer and cross-device access to photos**
  - **Receiving quick drops**: drag a file or folder onto the desktop floating ball and click your phone; your phone shows a system notification (`收到来自「…」的文件` / file received from device) and saves it to the **Default receive folder** (change it with **选择文件夹 / Choose folder** in **File Transfer**; conflicting names are renamed automatically, never overwritten). Turning off **Enable file transfer** stops receiving quick drops, while file transfers inside AI chats keep working.
  - **Let the computer fetch work photos from your album**: once storage permission is granted on the phone, your computer's agent can browse and read photo folders such as `/sdcard/DCIM`, screenshots or document directories over cross-device file tools and pull trip photos back to the computer for a slide deck — without you sending them one by one.
  - **Auditable access**: the interconnect page's **Interconnect access log** shows "this device accessing others" and "other devices accessing this device" — time, device, task purpose, operation and outcome — **never file contents**.

- **Dispatching tasks and remote sessions**
  - Tap any online device in the interconnect device list to browse its workspaces and chats, open any chat to watch streaming reasoning, tool calls and replies, type follow-up instructions, answer approval prompts, or stop the current turn. You can also **New chat** to hand a fresh task straight to that computer.
  - A computer can do the reverse and dispatch tasks to this phone's background engine, with results and output files returned to the caller (`mesh_return_files`). Next to the remote-control entry, the floating-orb button lets you send text or voice directly to the computer's floating-ball agent.

- **Remote control of a computer (turn your phone into a trackpad, keyboard and microphone)**
  - Tap **Remote control** (`meshRemoteTouchpadOpen`) next to an online Windows or Mac computer on the interconnect page:
    - **Trackpad gestures**: one-finger move / long-press drag, tap to click, two-finger right-click or scroll, and three-finger gestures (Windows Task View / Show Desktop / switch windows; macOS Mission Control / switch desktops, etc.). Pointer speed, scroll speed, natural scrolling and tap-to-click are adjustable.
    - **Keyboard and shortcuts**: common editing and window keys (Esc, undo, switch window, copy/paste, lock screen, etc.) plus custom modifier combinations.
    - **Text and voice straight into the cursor**: typed text goes directly to the computer's focused input position; **Hold to talk, send to computer cursor** transcribes when you release and types it at the cursor (slide up to cancel).
    - **Quick launch and orb integration**: scans installed apps on the computer for one-tap launch; remotely opens the computer's floating ball or hands voice straight to that ball's agent.
    - Live transport badge showing **Direct (P2P) / LAN / Relay / TURN**. The computer must grant Accessibility permission; on Windows, a foreground window running as administrator may block simulated input.

### Typical scenarios

- **Leave and keep going**: your main laptop is halfway through a task when you shut it down and head out. On your phone you open a new chat and say "continue the work we just did" — with shared memory it knows the progress, finds your always-on cloud PC (backup machine) and finishes the job there, sending the result back to your phone.
- **Trip recap deck**: back home, tell your computer "make a summary PPT of my recent trip" without any background briefing — it knows from Super Memory what you did, pulls the work photos straight from your phone's album, and assembles a complete slide deck.
- **Drop and done**: sending a file between devices no longer needs a messenger or cloud drive. Drop it onto the desktop floating ball and a phone or another computer receives it seconds later. For deeper detail and roadmap boundaries, see **[docs/personal-agent-swarm.en.md](docs/personal-agent-swarm.en.md)**.

<br>

## Data and permissions

Model requests go to the provider you configure. With phone control on, screen text needed by a task may be sent to the model, and vision-capable models may receive screenshots; read the app's permission notes first.

Anonymous usage statistics are on by default and can be turned off during onboarding or under Settings → Privacy & sharing. See the [FAQ](docs/guide/en/11-faq.md) for what is collected and what happens when it is off. Preview anything you share: whoever receives a link or file can save its contents.

With Interconnect and Cross-device Super Memory enabled, cross-device memories and device-to-device traffic use end-to-end encryption (Noise IK for transport; AES-256-GCM group-key envelopes for the optional mailbox), and the server stores no memory by default. Producing prose summaries makes a lightweight call to your configured model provider with the relevant snippets (falling back to local rule-based distillation on model errors, with sensitive-text redaction before storage). Cross-device access to local files or photos requires storage permission on this phone, and direct cross-device file or command operations leave an entry in the Interconnect access log without file contents. Leaving Interconnect removes this phone from other devices' lists.

## Risks

DSH Orb is an unofficial community project. It is not affiliated with, endorsed by, or a representative of DeepSeek.

- **AI is not infallible**: answers, code and actions can be wrong, and can be misled by malicious instructions in pages, messages or files. Verify important results; do not rely on AI output alone for medical, legal or financial decisions.
- **Tools have real effects**: commands, file changes and phone control on a local or remote host can cause data loss, privacy leaks, or loss of accounts, money or devices. Turning off confirmations, loosening app rules or lifting limits removes protection; keep the defaults and grant only the permissions you need.
- **Third-party services and cost**: models, remote hosts and plugins run under their own terms; data handling, availability and cost depend on what you choose. Running locally does not mean the model is offline.
- **No warranty**: to the extent permitted by law the software is provided "as is", without warranty of accuracy, availability or fitness for a particular purpose; see sections 15–17 of [LICENSE](LICENSE).

<br>

## Build from source

The flow below targets **Linux x86_64**. The toolchain script installs JDK 17, Flutter 3.47.7 and the Android SDK/NDK; the app requires Dart `^3.13.5`. You need Bash, Git, curl, tar, unzip, xz, Python 3, zstd, file and the usual GNU tools; re-resolving the Ubuntu package lock also needs gpgv.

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

The output is `app/build/app/outputs/flutter-apk/app-arm64-release.apk`. The runtime build uses the versions and checksums pinned in the repository and needs network access for dependencies. `--keep-daemon` keeps the Gradle daemon around, which suits environments that also build other Android projects.

To build x86_64, generate the matching runtime first:

```bash
bash runtime/build-runtime.sh x86_64
DSH_BETA_TOKEN_FILE= bash tooling/build-apk.sh -f x64 --keep-daemon
```

Without `app/android/key.properties`, a local release build falls back to the debug key and cannot overwrite an official APK with a different signature. Never commit release keys or signing files.

To print the APK build commands without running them:

```bash
DSH_BETA_TOKEN_FILE= bash tooling/build-apk.sh --dry-run -f all
```

Release conventions, signing and the update manifest are documented in [docs/release.md](docs/release.md).

## Layout

| Path | Contents |
| --- | --- |
| `app/` | Flutter UI and the Android Kotlin platform layer |
| `packages/dsh_client/` | Pure Dart client for the DSH Web API |
| `packages/dsh_remote/` | Pure Dart client for DSH Remote |
| `runtime/` | Linux runtime packaging, engine patches and the app bridge |
| `sdk/plugin-kit/` | Native plugin author kit; used in-repo, not published to npm |
| `examples/plugins/` | Example plugins |
| `docs/guide/`, `docs/plugins/` | User guide and plugin development docs |
| `tooling/` | Toolchain, APK build, release and diagnostics scripts |
| `site/share/` | Browser side of the chat share page |

## Contributing

Report bugs and suggest improvements in this repository's [Issues](https://github.com/mini-yifan/dsh-orb-android/issues). This repository **does not accept external pull requests**; see [CONTRIBUTING.en.md](CONTRIBUTING.en.md). Plugin authors can start with the [plugin guides](docs/plugins/en/README.md) and the [SDK](sdk/plugin-kit/README.en.md).

Report security problems privately as described in [SECURITY.en.md](SECURITY.en.md), never in a public issue.

## License and credits

This repository is released under [AGPL-3.0](LICENSE); `sdk/` and `examples/` are **MIT**. Third-party code and assets keep their own terms; see [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

- [DeepSeek Harness](https://github.com/deepseek-ai/deepseek-harness): what DSH Orb runs and connects to.
- [DSH Go](https://github.com/ccch1mneyyy/dsh-go) by [ccch1mneyyy](https://github.com/ccch1mneyyy): the upstream project this app derives from under AGPL-3.0. Its name, logo, and the Deepy and Whale girl mascots are not covered by the AGPL; see [ASSETS.md](ASSETS.md).
- [DSH-TUI](https://github.com/ccch1mneyyy/dsh-TUI): where the Deepy and Whale girl mascots come from; shipping them in the app is authorized.
- [ds-harness-remote](https://github.com/liguobao/ds-harness-remote): the remote connection builds on its project and servers, with thanks to its author; [dsh-mesh](https://github.com/mini-yifan/dsh-mesh), the multi-device interconnect and Super Memory stack, is likewise derived from its protocol and runtime.

DSH Orb uses its own name; the current launcher icon and pet art come from the upstream DSH Go / DSH-TUI material, which is not covered by the AGPL — see [ASSETS.md](ASSETS.md) for its terms.

<p align="center"><sub>DSH Orb is an unofficial client made by the community. It is not affiliated with or endorsed by DeepSeek. DeepSeek names and marks belong to their owners.</sub></p>
