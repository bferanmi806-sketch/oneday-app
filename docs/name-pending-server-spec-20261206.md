# 服务端改名规格（待裁 8 项按建议改，目标 320）

分支 `work/name-pending-320`，提交 `ad5d2de52`。应用侧已改，服务端改名**等 320 发版后再由部署线执行**，不是现在。

## 回滚基线

- 现行服 hermes-web-dev `data/cron/jobs.json` 已备份：
  `/vol1/1000/docker/hermes-web-dev/jobs.json.bak-20261206-name-rename`
- SHA256（备份前与备份后一致）：`f8d128ac7e0e4b35e7d12882f33e333b67018c09b787f33c33e3ee56a4ac78c7`
- 备份时 7 个任务全在，2 个待改名任务均为 enabled。旧服 hermes-nas-test 未动（只读核查：6 个任务全 disabled）。

## 为什么现在不改现行服（已核实的定序原因）

已装机 318／319 应用 `scheduledJob` 按 `jobName` 精确匹配旧名
`OneDay 每日动态`／`OneDay 每日点子`，其历史别名表里没有新名
`Hodie 每日动态`。现在改服务端名，已装机应用会认不出任务、
开关显示未开启，用户一点开启就会重复创建一个同名任务（一天
两份简报／点子）。320 应用已改新名＋旧名进历史别名，两边都
认得出，320 发版后再改服务端才安全。

## 改名表（320 发版后执行）

| 任务 id | 旧名 | 新名 | 周期 |
|---|---|---|---|
| 54140132aba1 | OneDay 每日动态 | Hodie 每日动态 | 30 8 * * * |
| 0bd1e7f22a42 | OneDay 每日点子 | Hodie 每日点子 | 0 21 * * * |

执行方式：`PUT /api/cron/jobs/{id}`，body
`{"updates": {"name": "<新名>"}}`（客户端已有 `updateCronJob`
封装）。**不直接改 jobs.json 文件、不重启容器**（现行服为公网
现行，用户会话在飞）。改一个、核对一个。

## 执行后核对清单

1. `GET /api/cron/jobs` 两个任务显示新名，id、周期、prompt、enabled 不变。
2. 320 应用定时任务页：`Hodie 每日动态`／`Hodie 每日点子`显示已开启，无重复任务。
3. 下一轮定时触发正常（动态 8:30、点子 21:00），活动列表不再出现 OneDay。
4. 旧名在服务端无残留（`GET /api/cron/jobs` 全量 grep）。

## 回滚

任一步核对不过：同一 PUT 接口把名字改回旧名（id 不变，任务
不丢）。jobs.json.bak 文件是改名前最后已知正确状态的记录；
只有 API 不可用时才考虑直接还原文件＋重启容器（重启前须确认
无在飞用户会话）。

## 第 2 项服务端：无任务可改

现行服与旧服 jobs.json 里都没有 `OneDay 系统轮`／`OneDay 目标`
任务（现行 7 个、旧服 6 个已全量核对）。第 2 项只有应用侧
HubCron 启发式改名（新 Hodie 模式＋旧 OneDay 模式留兼容兜底），
服务端无改名动作。

## 未决：OneDay 动态点子原生 tick（不在 8 项内，需另裁）

现行服另有一个 `OneDay 动态点子原生 tick`（id e1d79e43ac4f，
cron `17 * * * *`，script `feed_ideas_tick.py`，enabled），应用
仓内无任何按名引用。是否改 `Hodie 动态点子原生 tick` 未批，
本次未动，改名表亦未列。

## 技能：服务端旧技能不动

服务端已安装的 `oneday-daily-briefing`／`oneday-idea-harvester`
技能不动（定时任务 prompt 内联，不引用技能名，不影响执行）；
320 应用新开启时安装 `hodie-*` 技能。旧技能是否清理由部署线
定（可选，不影响功能）。
