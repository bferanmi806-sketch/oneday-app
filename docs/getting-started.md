# Getting started

Hodie is the iOS client. Your agent runs on a **Hermes** server you control. This page gets a first-time user from zero to a working chat.

## What you need

1. A reachable **Hermes** instance ([NousResearch/hermes-agent](https://github.com/NousResearch/hermes-agent)) — Dashboard + API on the same host is the usual setup.
2. An **iPhone with iOS 26+**, or Xcode 26 + Tuist if you build from source.
3. Your Dashboard **username/password**.

Server-side install and networking details: [deploy.md](deploy.md).

## Install the app

| Path | How |
| :--- | :--- |
| From source | `tuist generate` → open the workspace → scheme `OneDayApp` → Run. See [deploy.md § Build the iOS app](deploy.md#build-the-ios-app). |
| TestFlight / IPA | Use a signed build from your release channel when available. |

## First launch

1. Finish the three-act **一日伴** welcome (or skip).
2. Tap **连接我的 Hermes**.
3. Enter your server URL (HTTPS preferred; LAN HTTP is allowed for self-host).
4. Choose auth:
   - **Password** — Dashboard account; the app signs in and keeps the session in Keychain. Two server tracks exist during transition, and the app auto-detects which one yours is via `/v1/capabilities` — nothing to choose:
     - **Hodie server (modified Hermes)** — password manages everything: the session authorizes both dashboard and gateway, no key handoff.
     - **Stock Hermes** — same password sign-in, then the app receives the gateway key through the legacy key handoff. This path retires once the modified server becomes the release.
5. Connect. On success you land in chat.

Credentials never leave the device Keychain for a third-party cloud — see [PRIVACY-POLICY.md](PRIVACY-POLICY.md).

## First chat checklist

- Send a short message and confirm streaming replies.
- If the agent asks for a dangerous action, use the in-chat **approval** card.
- Open **资料 / Files** to confirm the workspace is reachable.
- Optional CN bootstrap: **Settings → Personalization → 快速部署配置包** (ships `hermes-kit-cn-v3.5`). Full steps in [deploy.md § Quick Deploy kit](deploy.md#quick-deploy-kit).

## Languages

The app UI ships **English, Simplified Chinese, Traditional Chinese, and French**. Repository docs: English README + [README.zh-CN.md](../README.zh-CN.md); this `docs/` tree is mixed EN / ZH by audience (see [docs README](README.md)).

## Next reading

- [Deploy](deploy.md) — Hermes, CI build, kit dual-path install, rollback
- [API surface](API-SURFACE.md) — what the client calls
- [Contributing](../CONTRIBUTING.md) — local build for contributors
