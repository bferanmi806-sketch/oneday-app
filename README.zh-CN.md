# OneDay — 开源版 Muse，跑在你自己的 Hermes 上

[English](README.md) · **简体中文**

![iOS 26](https://img.shields.io/badge/iOS-26-black)
![Swift 6](https://img.shields.io/badge/Swift-6.0-orange)
![SwiftUI](https://img.shields.io/badge/UI-SwiftUI-blue)
![License: MIT](https://img.shields.io/badge/License-MIT-green)
![PRs welcome](https://img.shields.io/badge/PRs-welcome-brightgreen)

**OneDay 是开源版的 Muse：住在你自己 [Hermes](https://github.com/NousResearch/hermes-agent) 服务器上的个人智能体 iOS 客户端。**

商业助理把智能体和数据放在别人的云上。OneDay 反过来：智能体是自托管的 Hermes，App 原生直连你的服务器——对话、旁观任务、审批高危操作、浏览文件、管理模型，中间没有第三方云。

住在里面的助手叫 **天天**——记得你说过的每一句「有天我会」，陪你把「有天」过成「这一天」。

品牌标记是蓝色几何环标——环没有合拢，像一句没说完的「有天……」；缺口旁那一点，是落下的句号：**有天，就是这一天。** 产品角色是胸口带日轮的 **一日伴**（头像、空态与贴纸），不作 App 图标。品牌故事与资产权利见 [`BRAND.md`](BRAND.md)。

> **状态：** 正式版 **1.0.0**。MIT。欢迎 Issue、PR 与共同维护。

## 截图

<p>
  <img src="docs/shots/home.jpg" width="250" alt="对话">
  <img src="docs/shots/feed.jpg" width="250" alt="动态">
  <img src="docs/shots/ideas.jpg" width="250" alt="点子">
  <img src="docs/shots/goals.jpg" width="250" alt="目标">
</p>

<sub>截图为 1.0.0（2026-12）：与天天对话、每日动态、点子、目标。共 12 张在 docs/shots/。</sub>

## 能力

- 一日伴品牌引导 → 暖色连接流（面板密码或 API 密钥；仅存本机钥匙串）
- 流式对话、工具卡、Muse 式陪聊反应、审批台账
- 会话、工作台账、资料、动态 / 点子 / 目标
- **快速部署配置包** — 内置中文技能 / 模板 / 定时任务（`hermes-kit-cn-v4.0`）
- 自备模型与供应商、语音输入、本机连接器（按数据集开关隐私）
- 默认主题「一日伴日轮」；iOS 26 Liquid Glass；英 / 简 / 繁 / 法

## 快速开始

1. 部署 **Hermes** — [官方仓库](https://github.com/NousResearch/hermes-agent)。探活：`curl -fsS https://你的域名/health`
2. 编译 OneDay：

```sh
tuist generate   # 需要 Xcode 26 + Tuist；Scheme 选 OneDayApp
```

3. 用面板密码或 API 密钥连接 → 开始对话。
4. 可选：设置 → **快速部署配置包**，安装中文开箱包。

**完整路径：** [入门](docs/getting-started.md) · [部署](docs/deploy.md)

## 文档

| 文档 | 用途 |
| :--- | :--- |
| [docs/](docs/README.md) | 文档索引（用户 / 工程 / 运维 / 归档） |
| [入门 Getting started](docs/getting-started.md) | 首次连接与首聊 |
| [部署 Deploy](docs/deploy.md) | Hermes + App + 快速部署包 |
| [API 面](docs/API-SURFACE.md) | 客户端对接的 Hermes 接口 |
| [发版与回退](docs/release-rollback-runbook.md) | 特性开关、IPA、服务端回退 |
| [隐私政策](docs/PRIVACY-POLICY.md) · [用户协议](docs/USER-AGREEMENT.md) | 法务 |
| [CONTRIBUTING.md](CONTRIBUTING.md) | 贡献者本地构建 |
| [hermes-native-skills-cn/](hermes-native-skills-cn/) | 配置包源码 + [5 分钟上手](hermes-native-skills-cn/QUICKSTART-新用户5分钟上手.md) |

## 仓库结构

```
Sources/OneDayCore   # API、SSE、传输层、配置包解析
Sources/OneDayDesign # 设计令牌与共用组件
Sources/OneDayApp    # 连接、对话、中枢、资料、设置
App/Resources        # 资源与 hermes-kit-cn-v4.0.zip
Tests/               # 单测与 UI 测
docs/                # 产品、API、运维、品牌、设计归档
```

## 环境要求

- 设备可访问的 Hermes 服务器
- iPhone **iOS 26+**
- 编译：**Xcode 26** + [Tuist](https://tuist.dev)

## 参与贡献

见 [CONTRIBUTING.md](CONTRIBUTING.md)。优先认领 `good first issue` / `help wanted`。

## 许可

- **源码：** [MIT](LICENSE)
- **品牌 / 一日伴：** 权利保留 — [BRAND.md](BRAND.md)（MIT **不**转授这些资产）
