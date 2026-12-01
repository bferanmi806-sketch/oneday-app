# OneDay 卡片字段字典（按需查阅）

客户端：`ChatCardCodec` 识别 `[[card:<kind>|{...}]]`。非法 → 不渲卡。

## list
```json
{
  "id": "可选",
  "title": "总标题",
  "rows": [
    {"kind": "plain", "title": "主标题", "subtitle": "副说明"},
    {"kind": "link", "title": "可点链接", "subtitle": "可选", "url": "https://..."},
    {"kind": "reply", "title": "按钮短标签", "send_text": "点选后发出的完整句子"}
  ]
}
```
- `rows` 非空；`link` 必须有 `url`；`reply` 的 `send_text` 缺省＝`title`。

## image_pick
```json
{
  "id": "可选",
  "image_urls": ["https://...", "https://..."],
  "allow_multiple": false
}
```
- 最多 4 张；回传 `Option N`（1-based）。

## connect
```json
{
  "service": "服务显示名",
  "service_key": "google_calendar",
  "permission_summary": "将获得：读取与创建日历事件",
  "auth_url": "https://真实OAuth或授权页",
  "icon": "calendar"
}
```

## schedule
```json
{
  "date": "2026-12-01",
  "title": "可选展示标题",
  "is_sample": false,
  "events": [
    {"start": "09:00", "end": "10:00", "title": "事项", "location": "地点"}
  ]
}
```
- 空 `events` 允许（客户端显示「这一天暂无安排」）；示例须 `is_sample: true` 或标题含「示例」。

## letter
```json
{
  "subject": "主题",
  "salutation": "称呼，",
  "body": "正文，可多段\\n换行",
  "signoff": "落款",
  "date": "2026-11-30",
  "briefing_id": "可选"
}
```
- `body` 必填非空。

## map
```json
{
  "places": [
    {"name": "地点名", "address": "完整地址", "lat": 31.23, "lng": 121.47, "rating": 4.5}
  ],
  "route": [{"lat": 31.23, "lng": 121.47}, {"lat": 31.24, "lng": 121.48}]
}
```
- `places` 非空；`lat`∈[-90,90]，`lng`∈[-180,180]；坐标须来自查询或用户给定。

## product
```json
{
  "items": [
    {
      "id": "sku或查询id",
      "name": "商品名",
      "image_url": "https://...",
      "price": "¥199",
      "merchant": "商家",
      "spec": "规格一行",
      "url": "https://购买或详情"
    }
  ]
}
```
- 也支持单商品扁平：`{"name":"...","price":"...","image_url":"..."}`。

## cart
```json
{
  "lines": [
    {"product": {"id": "1", "name": "商品", "price": "¥99"}, "quantity": 2}
  ],
  "total_price": "¥198",
  "checkout_url": "https://结算页"
}
```

## hotel
```json
{
  "hotel_id": "可选",
  "name": "酒店名",
  "image_url": "https://...",
  "rating": 4.6,
  "location": "区域/地址",
  "stay": "12-01 → 12-03 · 2晚",
  "rooms": [
    {
      "name": "大床房",
      "bed": "1.8m",
      "cancellation": "免费取消至入住前1天",
      "total_price": "¥1280"
    }
  ]
}
```
- `total_price` 为**整段住宿总价**（非单晚）。

## flight
```json
{
  "title": "上海 → 北京 · 12月1日",
  "flights": [
    {
      "airline": "东航",
      "flight_number": "MU5137",
      "depart_time": "08:00",
      "arrive_time": "10:25",
      "route": "SHA → PEK",
      "stops": "直飞",
      "price": "¥680",
      "seats_left": "可选"
    }
  ]
}
```

## html
```json
{"html": "<p>...</p>", "state": "可选初始状态"}
```
- 体积上限约 1MB；仅主题 CSS 变量由客户端注入。

## 别名
| 别名 | 正规 kind |
| :--- | :--- |
| `image_choice` / `images` | `image_pick` |
| `agenda` | `schedule` |
| `widget` | `html` |
| `products` | `product` |
| `shopping_cart` | `cart` |
| `flights` / `hotels` | `flight` / `hotel` |
