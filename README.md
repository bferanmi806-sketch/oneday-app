# OneDay — an open-source Muse, running on your own Hermes

**English** · [简体中文](README.zh-CN.md)

![iOS 26](https://img.shields.io/badge/iOS-26-black)
![Swift 6](https://img.shields.io/badge/Swift-6.0-orange)
![SwiftUI](https://img.shields.io/badge/UI-SwiftUI-blue)
![License: MIT](https://img.shields.io/badge/License-MIT-green)
![PRs welcome](https://img.shields.io/badge/PRs-welcome-brightgreen)

**OneDay is an open-source Muse: a personal AI companion that lives on your own [Hermes](https://github.com/NousResearch/hermes-agent) server.**

Commercial assistants keep your agent — and your data — in someone else's cloud. OneDay flips that: Hermes is self-hosted; this app is the native iOS client. Chat, watch work, approve actions, browse files, manage models — straight to *your* host.

The assistant inside is **Tiantian （天天）** — it remembers every “one day I will…” you have ever said, and helps you turn someday into today.

The brand mark is a blue geometric ring — a circle left open, like an unfinished “one day…”, with a single dot beside the gap: the full stop. **One Day is Today.** The product character is **一日伴 (Day Companion)** — a felt character with a sun disk on the chest, used for avatars and empty states, not the app icon. Brand story and brand rights: [`BRAND.md`](BRAND.md).

> **Status:** Stable **1.0.0**. MIT. Issues, PRs, and co-maintainers welcome.

## Screenshots

<p>
  <img src="docs/shots/home.jpg" width="250" alt="Chat">
  <img src="docs/shots/feed.jpg" width="250" alt="Feed">
  <img src="docs/shots/ideas.jpg" width="250" alt="Ideas">
  <img src="docs/shots/goals.jpg" width="250" alt="Goals">
</p>

<sub>Screenshots from 1.0.0 (2026-12) — chat with Tiantian （天天）, daily feed, ideas, goals. Full set of 12 in docs/shots/.</sub>

## Features

- Brand onboarding with 一日伴 → warm connect (password or API key; Keychain only)
- Streaming chat, tool cards, Muse-style companion reactions, approvals ledger
- Sessions, work ledger, files, feed / ideas / goals
- **Quick Deploy kit** — in-app Chinese skills / templates / cron (`hermes-kit-cn-v4.0`)
- BYO models & providers, voice dictation, on-device connectors (per-dataset privacy switches)
- Default **一日伴日轮** theme; iOS 26 Liquid Glass; EN / 简 / 繁 / FR

## Quick start

1. Deploy **Hermes** — [official repo](https://github.com/NousResearch/hermes-agent). Smoke: `curl -fsS https://YOUR_HOST/health`
2. Build OneDay:

```sh
tuist generate   # Xcode 26 + Tuist; scheme OneDayApp
```

3. Connect with Dashboard password or API key → chat.
4. Optional: **Settings → 快速部署配置包** for the CN kit.

**Full path:** [Getting started](docs/getting-started.md) · [Deploy](docs/deploy.md)

## Documentation

| Doc | For |
| :--- | :--- |
| [docs/](docs/README.md) | Index (user / eng / ops / archive) |
| [Getting started](docs/getting-started.md) | First connect & first chat |
| [Deploy](docs/deploy.md) | Hermes + App + Quick Deploy kit |
| [API surface](docs/API-SURFACE.md) | Client ↔ Hermes contracts |
| [Release / rollback](docs/release-rollback-runbook.md) | Flags, IPA, server rollback |
| [Privacy](docs/PRIVACY-POLICY.md) · [Agreement](docs/USER-AGREEMENT.md) | Legal (ZH) |
| [CONTRIBUTING.md](CONTRIBUTING.md) | Build for contributors |
| [hermes-native-skills-cn/](hermes-native-skills-cn/) | Kit source + [5-min ZH quickstart](hermes-native-skills-cn/QUICKSTART-新用户5分钟上手.md) |

## Project layout

```
Sources/OneDayCore   # API, SSE, transport, kit parser
Sources/OneDayDesign # tokens & shared UI
Sources/OneDayApp    # connect, chat, hub, files, settings
App/Resources        # assets + hermes-kit-cn-v4.0.zip
Tests/               # OneDayCoreTests, UI tests
docs/                # product, API, ops, brand, design archive
```

## Requirements

- Hermes server reachable from the device
- iPhone **iOS 26+**
- Build: **Xcode 26** + [Tuist](https://tuist.dev)

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md). Prefer issues labeled `good first issue` / `help wanted`.

## License

- **Source:** [MIT](LICENSE)
- **Brand / 一日伴:** reserved — [BRAND.md](BRAND.md) (MIT does **not** relicense those assets)
