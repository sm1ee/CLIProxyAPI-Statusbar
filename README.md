> [!IMPORTANT]
> **CLI Proxy API Status Bar has moved to [PoolBar](https://github.com/sm1ee/PoolBar).**
> PoolBar does everything this app did and also shows Direct OAuth accounts, local CLIs, EasyCLIProxyAPI (CLIProxyAPI), and codex-lb in one menu bar app. Its `Import Existing` button brings over your saved servers from this app.
> This repository is archived and no longer receives updates.
>
> Install: `brew install --cask sm1ee/tap/poolbar` · Website: <https://smlee.io/PoolBar/>

<h1 align="center">CLI Proxy API Status Bar</h1>

<p align="center">
  A native macOS menu bar app for EasyCLIProxyAPI: multi-provider account quota, subscription tiers, pace, usage charts, and quick account controls without opening the dashboard.
</p>

<p align="center">
  <a href="https://github.com/sm1ee/CLIProxyAPI-Statusbar/releases/latest"><img src="https://img.shields.io/github/v/release/sm1ee/CLIProxyAPI-Statusbar?label=release" alt="Latest release"></a>
  <img src="https://img.shields.io/badge/macOS-13%2B-blue" alt="macOS 13+">
</p>

<p align="center">
  <img src="assets/statusbar.png" width="420" alt="CLI Proxy API Status Bar menu showing provider-grouped status bar meters, Claude, Codex, and Copilot accounts with subscription tiers, routing priority and status controls, and a 7-day usage chart">
</p>

Built on the native AppKit panel, badge, chart, and menu architecture of [Codex LB Status Bar](https://github.com/sm1ee/codex-lb-statusbar).

## Install

Download `CLIProxyAPIStatusBar-<version>.dmg` from the [latest release](https://github.com/sm1ee/CLIProxyAPI-Statusbar/releases/latest) and drag `CLIProxyAPIStatusBar.app` to `Applications`.

On first launch:

1. The app is ad-hoc signed, not notarized, so macOS may block it. Open **System Settings → Privacy & Security** and choose **Open Anyway**.
2. Open **Settings...** (`⌘,`) from the menu bar item, set your EasyCLIProxyAPI dashboard URL (default `http://127.0.0.1:9317`), and sign in with your dashboard password.
3. Allow notifications if you want quota and account alerts.

Requires macOS 13 or later and a running EasyCLIProxyAPI server. After installing, the app self-updates from GitHub Releases.

## Features

**Menu bar**
- **Provider-grouped per-account meters** (`Per account` / `Per account + name`) — groups active accounts by provider with one official vector logo per group and a subtle divider between providers, showing split `5h`/`Weekly` bars (or `Weekly`/`Fable` on Claude Ultra), the tightest remaining percentage with its window tag (`5h`, `W`, `F`) beside each bar, and truncated account names above.
- **Combined meters & sparkline** — switch between `Combined`, `Combined + percent`, `Per account`, and `Per account + name`, with an optional token-usage sparkline.
- **Color modes** — `Full Color` (default: green `>=70%`, amber `30–69%`, red `<30%`), `Warnings Only`, `Usage Only`, or `Monochrome`.
- **Quick actions** — right-click (or Control-click) any account bar in the menu bar to open its actions menu; press `⌥⌘P` to open the main menu from anywhere.

**Accounts**
- **Multi-provider support** — official vector icons and subscription tier detection for **Claude** (`Ultra`, `Max`, `Pro`, `Team`, `Free`), **Codex / OpenAI** (`Plus`, `Pro`, `Team`), **GitHub Copilot**, **Gemini**, **Antigravity**, **Grok (xAI)**, **Qwen**, **Kimi**, and quota plugins.
- **Quota & pace** — 5h, Weekly, and scoped model limits (such as Claude `Fable / Mythos` 50% weekly caps on Ultra/Max) with remaining percentages, reset countdowns, even-pace markers, and reserve / depletion estimates.
- **Rate-limit reset credits** — redeem banked quota reset credits directly from the account card or right-click menu with confirmation and idempotent retry: **Claude** (`Reset Full` for Weekly + Fable/Mythos and `Reset Fable` for Fable/Mythos-only grants via `cedar_ember`) and **Codex / ChatGPT** (`Reset Quota` selecting the earliest-expiring credit), automatically clearing proxy cooldowns afterward.
- **One-click controls** — click the priority pill to cycle routing priority (`Normal`, `Priority +1`, `Priority -1`); click the status pill to pause, resume, clear cooldowns, or re-authenticate.
- **Right-click menu** — view full account details, open the dashboard, copy account or auth index, pause/resume, refresh OAuth token, reset cooldown, edit note, set custom numeric routing priority, or sign in again via OAuth.
- **Header filters** — live in-menu refresh, automatic multi-provider filter chip (`All` / `Claude` / `Codex` / …), sort order cycling, and a needs-attention filter.

**Usage & alerts**
- **Usage summary** — estimated cost (for priced requests), total tokens, request count, error rate, and a bar, line, or area chart over the last 24 hours, 7 days, or 30 days.
- **Refresh & resilience** — accounts and usage refresh every 30 seconds; provider quotas refresh every 5 minutes (manual refresh updates both). When offline, the last snapshot stays visible and dimmed.
- **Notifications & updates** — alerts for low average quota (`<30%` / `<10%`), accounts needing attention, expiring reset credits, and EasyCLIProxyAPI server updates. Self-updates from GitHub Releases with a download progress window and **Check for Updates...** in the menu.

## Security & privacy

- Connects only to your configured EasyCLIProxyAPI dashboard (`/api/auth/*`, `/api/rpc/*`) and GitHub (`api.github.com` for app update checks and release downloads).
- Updates are installed only when the DMG's SHA-256 matches GitHub's published release digest, the bundle identifier and version match, and `codesign --verify --deep --strict` passes.
- Dashboard passwords are stored per server URL in the macOS Keychain (`Settings → Forget Saved Login` removes them).
- Preferences are stored locally in `UserDefaults`. If connecting to a remote server, use a trusted LAN or HTTPS.

## Build

Requires macOS 13+ and the Xcode command line tools.

```bash
./build.sh                        # build/CLIProxyAPIStatusBar.app
./build-dmg.sh                    # dist/CLIProxyAPIStatusBar-<version>.dmg
xcrun swiftc -parse-as-library StatusBarLogic.swift StatusBarLogicTests.swift -framework Foundation -o build/logic-tests && ./build/logic-tests
```
