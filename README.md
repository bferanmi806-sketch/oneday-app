# OneDay — an open-source Muse, running on your own Hermes

![iOS 26](https://img.shields.io/badge/iOS-26-black)
![Swift 6](https://img.shields.io/badge/Swift-6.0-orange)
![SwiftUI](https://img.shields.io/badge/UI-SwiftUI-blue)
![License: MIT](https://img.shields.io/badge/License-MIT-green)
![PRs welcome](https://img.shields.io/badge/PRs-welcome-brightgreen)

**OneDay is an open-source Muse: a personal AI companion that lives on your own Hermes server.**

Commercial personal AI assistants run your agent — and keep your data — on someone else's cloud. OneDay flips that around. The agent is **Hermes**, self-hosted on a server you control, and OneDay is its fully native iOS client: chat with your companion, watch it work, approve its actions, browse files and manage models from your iPhone. No third-party cloud in the middle — the app talks directly to *your* server.

The face of the product is **一日伴 (Day Companion)** — a felt character with a sun disk on its chest. Same character across chat, onboarding, and empty states; outfits change, the species never does. Brand rights for the character are separate from the MIT source license — see [`BRAND.md`](BRAND.md) and [`docs/brand/yiriban.md`](docs/brand/yiriban.md).

## Why "OneDay"?

"One day…" is how every wish begins — *one day I'll start, one day I'll change, one day I'll get there.* OneDay pulls that day back to today: start today, and live every day well, one day at a time. The in-app welcome story is the same arc — meet 一日伴, the sun on the chest, then connect your Hermes and bring it home.

> **Status:** Active development, current line **0.51.x**. MIT, maintained by the original author; issues, PRs and co-maintainers welcome.

## Screenshots

<p>
  <img src="docs/shots/02-chat.png" width="250" alt="Chat">
  <img src="docs/shots/01-connect.png" width="250" alt="Connect to your server">
  <img src="docs/shots/04-overview.png" width="250" alt="Overview">
</p>

<sub>Screenshots are from an earlier release and are being re-shot for the current interface (brand onboarding + 一日伴).</sub>

## Features

- **Brand onboarding** — three-act welcome with 一日伴, then a warm connect flow (password or API key); credentials stay in the device Keychain
- **Streaming chat** — block-level rendering, tool-call cards, Muse-style companion reactions on your messages, image lightbox and file preview
- **Approvals** — agent asks, you approve / deny / always-allow, with a full audit ledger
- **Sessions & messaging channels** — conversations you start, plus channel sessions from Hermes-side messaging
- **Work ledger** — background and scheduled work with live status
- **Files** — browse, preview and manage the agent's working files
- **Feed, Ideas, Goals** — the agent watches the world, proposes next steps, and tracks goals
- **Quick deploy kit** — Settings → Personalization → 快速部署配置包; ships with built-in `hermes-kit-cn-v3.5.zip` (skills / templates / cron presets) and dual-path install (direct write when allowed, honest fallback when `skills/` is locked)
- **Model & provider management** — bring your own providers, switch per session
- **Voice dictation** and on-device connectors (calendar, contacts, reminders, health) with one-switch-per-dataset privacy
- **Themes** — default **一日伴日轮** chat theme aligned with the brand sun disk; more packs in Appearance
- **iOS 26 native design** — Liquid Glass, token-driven UI, Dark Mode and Dynamic Type
- **Four languages** — English, Simplified Chinese, Traditional Chinese, French

## Requirements

- A running **Hermes** server — see `docs/API-SURFACE.md` for the API surface this client targets
- iPhone with **iOS 26+**
- To build: Xcode 26 + [Tuist](https://tuist.dev)

## Build & run

```sh
tuist generate   # generates OneDay.xcodeproj / workspace
```

Open in Xcode, scheme `OneDayApp`, run. Unit tests live in `OneDayCoreTests`.

First launch: brand welcome → connect with password (Dashboard) or API key. Optional: import the built-in CN kit from Settings after you are connected.

## Project layout

- `Sources/OneDayCore` — logic, API models, SSE, HTTP transport / telemetry, quick-deploy kit parser
- `Sources/OneDayDesign` — design tokens and shared components
- `Sources/OneDayApp` — UI: connect, chat, hub, files, settings, quick deploy
- `App/Resources` — assets, App Icon, `hermes-kit-cn-v3.5.zip`
- `Tests/` — unit and UI tests
- `docs/` — API notes, design records, [`docs/brand/`](docs/brand/) IP specs
- [`BRAND.md`](BRAND.md) — brand asset license boundary (一日伴)

## 中文简介

**OneDay 是开源版的 Muse：住在你自己 Hermes 服务器上的个人智能体客户端。**

商业产品把智能体和数据放在别人的云上；OneDay 反过来——智能体是自托管的 **Hermes**，App 原生直连你的服务器。产品形象是胸口带日轮的 **一日伴**：同一角色换装换姿态，不换物种。角色与商标资产权利见 [`BRAND.md`](BRAND.md)，不随 MIT 源码一并转授。

### 为什么叫 OneDay

「One day」是许愿时的那句「总有一天」。OneDay 想把那一天拉回今天——欢迎页三幕故事也是同一条线：遇见一日伴 → 胸口的日轮 → 连接 Hermes，接回家。

### 最近能力摘录

- 品牌引导与暖色登录连续画风；默认聊天主题「一日伴日轮」
- 设置内 **快速部署配置包**（内置 `hermes-kit-cn-v3.5`）：权限探测、全自动直写或诚实兜底交给软圆 / 终端
- 陪聊向 AI 自反应（对标 Muse）：表情贴在用户气泡角，而非工具型赞踩条

版本持续更新（当前 **0.51.x**），MIT 开源。欢迎从 help wanted issue 上手，或开 issue 一起维护。

## Contributing

PRs and new maintainers are welcome — start with [CONTRIBUTING.md](CONTRIBUTING.md).

## License

- **Source code:** MIT — see [LICENSE](LICENSE).
- **Brand / 一日伴 assets:** reserved as described in [BRAND.md](BRAND.md); the MIT license does **not** relicense those assets.
