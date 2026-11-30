# OneDay documentation

English is the default for the repository front door ([`README.md`](../README.md)). Product and ops docs below are written for the people who ship and run OneDay; several legal / brand pages are Chinese-first because that is the locale they ship in.

**Start here**

| Audience | Document |
| :--- | :--- |
| New user | [Getting started](getting-started.md) |
| Deploy Hermes + App + kit | [Deploy](deploy.md) |
| Contributor | [Contributing](../CONTRIBUTING.md) |
| 简体中文 | [README.zh-CN.md](../README.zh-CN.md) |

## User & product

| Doc | What it covers |
| :--- | :--- |
| [getting-started.md](getting-started.md) | Prerequisites, first connect, first chat, optional CN kit |
| [deploy.md](deploy.md) | Hermes server, build the iOS app, Quick Deploy kit, dual-path install |
| [PRIVACY-POLICY.md](PRIVACY-POLICY.md) | Privacy policy (Chinese) |
| [USER-AGREEMENT.md](USER-AGREEMENT.md) | User agreement (Chinese) |
| [brand/yiriban.md](brand/yiriban.md) | 一日伴 character IP spec |
| [../BRAND.md](../BRAND.md) | Brand license boundary vs MIT source |

## Engineering reference

| Doc | What it covers |
| :--- | :--- |
| [API-SURFACE.md](API-SURFACE.md) | Hermes API surface this client targets |
| [API-PATHS.txt](API-PATHS.txt) | Path inventory |
| [version-compatibility-contract.md](version-compatibility-contract.md) | App / Hermes / companion version gates |
| [short-lived-token-adr.md](short-lived-token-adr.md) | Access-token lifetime ADR |
| [hub-activity-retention.md](hub-activity-retention.md) | Hub activity retention rules |
| [mac-parity.md](mac-parity.md) | macOS parity notes |

## Operations

| Doc | What it covers |
| :--- | :--- |
| [release-rollback-runbook.md](release-rollback-runbook.md) | Feature flags, IPA rollback, server patch rollback |
| [lifecycle-acceptance-checklist.md](lifecycle-acceptance-checklist.md) | Release acceptance checklist |

## Kit (bundled with the app)

| Doc | What it covers |
| :--- | :--- |
| [../hermes-native-skills-cn/README.md](../hermes-native-skills-cn/README.md) | Chinese native skills / workspace pack |
| [../hermes-native-skills-cn/QUICKSTART-新用户5分钟上手.md](../hermes-native-skills-cn/QUICKSTART-新用户5分钟上手.md) | 5-minute kit bootstrap (Chinese) |

App ships a packaged zip as `App/Resources/hermes-kit-cn-v3.5.zip`. In-app path: **Settings → Personalization → 快速部署配置包**.

## Design history & measurements (archive)

Long-form design records, shell measurement logs, and milestone notes live in this tree for maintainers. They are **not** the getting-started path:

- `DESIGN-V2.md`, `DESIGN-V3-NOTES.md`, `DESIGN-V4.md`, `DESIGN-SHELL-BATCH2.md`
- `M1-NOTES.md`, `M2-DISCOVERY.md`, `PHASE3-HUB.md`
- `shell-batch2-measurements/`, `shell-float-fix/`, `drawer-edge-measurements/`
- `HERMES_V23_REFACTOR_CHECKLIST.md`, `reference/`

Root-level scratch notes (`BRIEF.md`, `BUILD-NOTES.md`, `STREAMING_*.md`, `INTEGRATION_GUIDE.md`) are working papers from past branches — prefer the indexed docs above for anything you link externally.
