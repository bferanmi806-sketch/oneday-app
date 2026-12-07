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
| From source | `tuist install && tuist generate` → open the workspace → scheme `OneDayApp` → Run. See [deploy.md § Build the iOS app](deploy.md#2-build-the-ios-app). |
| TestFlight / IPA | Use a signed build from your release channel when available. |

## First launch

On the login screen, choose **先体验一下（无需服务器）** for a local demo, or connect your own agent:

1. Choose **密码登录** and enter the HTTPS server address and your Hermes dashboard username and password.
2. Tap **验证并连接**. Compatible servers authorize chat and management with the password session. The **高级** tab offers additional connection options.
3. Open chat and send a message or select a suggested conversation starter.

Credentials never leave the device Keychain for a third-party cloud — see [PRIVACY-POLICY.md](PRIVACY-POLICY.md).

## First chat checklist

- Send a short message and confirm streaming replies.
- If the agent asks for a dangerous action, use the in-chat **approval** card.
- Open **资源库 / File library** to confirm the workspace is reachable.
- In **Settings**, check monthly token usage or manage connectors, device permissions and skills. To install the optional Chinese kit, search Settings for **部署包**. See the [deployment guide](deploy.md#3-quick-deploy-kit-optional-chinese-bootstrap).

## Languages

The app UI ships **English, Simplified Chinese, Traditional Chinese, and French**. Repository docs: English README + [README.zh-CN.md](../README.zh-CN.md); this `docs/` tree is mixed EN / ZH by audience (see [docs README](README.md)).

## Next reading

- [Deploy](deploy.md) — Hermes, CI build, kit dual-path install, rollback
- [API surface](API-SURFACE.md) — what the client calls
- [Contributing](../CONTRIBUTING.md) — local build for contributors
