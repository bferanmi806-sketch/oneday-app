# Withings 字段与聚合口径（组查询前读）

字段一律用带单位的规范名（如 `body_mass_kg`、`hr_average_bpm`），不用 Withings 官方的数字型测量类型 id，也不用无单位的原生名（如 `weight`、`calories` 不是规范名）。某类别具体有哪些字段，以接入通道返回的字段清单为准，组查询前先查清单确认。

## 三类数据

### 日汇总（daily-metrics）
活动与身体测量的日聚合，可按 `hourly | daily | weekly` 出桶（默认 daily）。桶记录带 `date` / `hour` / `week_start` 与记录数，没有单条 id。

聚合规则（查询口径自带，拿到桶数据后不要二次聚合）：

| 聚合方式 | 字段（示例） |
|---|---|
| 求和 | `step_count`、`active_energy_burned_kcal`、`total_calories_kcal`、`distance_walking_running_meters`、`elevation_climbed_meters`、各类活动时长（`soft/moderate/intense_activity_duration_sec`） |
| 均值 | `hr_average_bpm` |
| 最大值 | `hr_max_bpm` |
| 桶内最后一次 | 体重、血压、体脂等身体测量（如 `body_mass_kg`） |

### 睡眠（sleep）
一次睡眠一行：评分、各分期时长、总时长、平均心率、呼吸率。记录带 `id`、起止时间与时区。

### 锻炼（workout）
一次锻炼一行：类型名、时长、距离、热量、心率。记录带 `id`、起止时间与时区。

## 时间口径

- 日期时间按记录自身时区呈现为本地时间 `YYYY-MM-DD HH:MM:SS`，汇报时以用户时区为准。
- 查询起止日期均为包含当天；`end-date` 不填默认到今天。

## 兜底

规范字段覆盖不到的冷门测量（个别心电、血氧原始项等），经官方 API 原始端点读取，汇报时注明来源为原始接口，字段按官方文档原样解释，不套用上表聚合规则。
