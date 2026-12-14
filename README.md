# Dev Monitor & Services (`dev-ops`)

A unified, chart-first system monitor, AI agent watchdog, local dev-port manager, and Docker controller built natively in Luau for [Zeron](https://zeron.sh) (Linux).

一款面向 [Zeron](https://zeron.sh)（Linux）的原生 Luau 集成插件：集 **GPU 实时性能统计图、AI 进程与孤儿进程守卫、本地开发端口预览、Docker / Compose 控制** 于一体。

---

## Features / 核心功能

- **Unified Telemetry Stage / 一体化统计图舞台**
  - 4-column KPI switcher (**CPU · Memory · Network & Hardware · Local Services**) driving a full-width GPU `ui.canvas` chart with **hover-scrubbing** historical inspection.
  - Per-thread CPU bar chart, stacked memory breakdown bar, AMD/Intel CPU & GPU & NVMe temperatures, battery watts, network Rx/Tx, and disk I/O.
  - 5-step system health indicator (**Idle · Healthy · Busy · Strained · Critical**).
- **Local Dev Ports & Docker / 本地端口与 Docker**
  - Clickable `:port` preview badges next to active Zeron sessions whose worktree runs a listening server.
  - Listening port list joined with live per-port **CPU % & RAM**, one-click browser open, URL copy, and safe process stop.
  - Docker container **Start / Stop / Restart** + auto-detected `compose.dev.yaml` / `compose.yaml` **Up / Down** controls.
  - Localhost (`127.0.0.1`) live service topology map.
- **AI Agent Watchdog / AI 进程与孤儿进程守卫**
  - Groups memory & CPU by AI/dev families (`Zeron`, `Codex`, `Claude Code`, `OpenCode`, `Docker`, `Node.js`, `Python`, `Rust`, etc.).
  - Detects **agents running outside Zeron** and **orphaned dev processes** (deleted working directory or dead parent `PPID=1`).
  - One-click **Ask Agent to Clean Up** and per-process **Ask AI** (`zeron.compose`), plus two-step **Stop → Confirm → 3s Force Kill** protection.
  - Desktop alerts when RAM reaches Critical or when an agent session waits for input for > 10 minutes.
- **Compact Sidebar Footer / 侧边栏底部微监控卡**
  - Labeled CPU & RAM hairline meters, custom vector icons for active ports & Docker containers, and CPU temperature.
- **Bilingual / 双语界面**: English & 简体中文 (`locales/en.json`, `locales/zh-Hans.json`).

---

## Installation / 安装方式

### Option 1: Install from GitHub Release (Recommended)
1. Open Zeron → **Settings → Plugins → Install…**
2. Paste the latest release URL:
   ```text
   https://github.com/codexlin/zeron-dev-ops/releases/latest
   ```
3. Review the permissions and click **Allow**.

### Option 2: Install from Repository
In Zeron → **Settings → Plugins → Install…**, enter:
```text
codexlin/zeron-dev-ops
```

### Option 3: Install from `.zeron-plugin` file
Download `dev-ops-1.1.1.zeron-plugin` from [Releases](https://github.com/codexlin/zeron-dev-ops/releases) and select it in **Settings → Plugins → Install…**.

---

## Requirements / 运行环境

- **Linux** (reads `/proc` and `/sys/class/{hwmon,power_supply}` via `python3` stdlib — zero third-party Python packages required)
- Optional: `docker` CLI for the Docker & Compose features

## Permissions / 权限说明

Nothing leaves your machine (no network requests). Declared commands are limited to `python3` (local `/proc` & `/sys` inspection), `docker` (container & compose actions), and `kill` (two-step confirmed process stop).

## License

[MIT](LICENSE)
