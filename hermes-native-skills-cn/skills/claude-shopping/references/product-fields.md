# 商品字段契约（发 product / cart 卡时读）

经技能 Muse-聊天卡片 的标记通道发卡，字段以该技能的 references 为准；本文件只记购物场景的字段口径。

## product 卡

```json
{
  "items": [
    {
      "id": "商品唯一标识（查询结果给的 id，没有就用商品页 URL）",
      "name": "商品名（与商品页标题一致，不改写）",
      "image_url": "主图直链（来自商品页核验过的图片）",
      "price": "¥199（带币种；促销价在前时另注原价）",
      "merchant": "商家/店铺名",
      "spec": "规格一行（尺码/型号/容量等关键规格）",
      "url": "https://商品详情页"
    }
  ]
}
```

- 也支持单商品扁平写法：`{"name":"...","price":"...","image_url":"..."}`。
- 字段纪律：name、price、url、image_url 必须逐字来自真实查询结果或商品页；结果里没有的字段宁可省略，不许补写。

## cart 卡

```json
{
  "lines": [
    {"product": {"id": "1", "name": "商品", "price": "¥99"}, "quantity": 2}
  ],
  "total_price": "¥198",
  "checkout_url": "https://商家结算页（真实存在才填）"
}
```

- `total_price` 必须与逐行小计对得上，并注明是否含运费。
- 这是待购汇总卡，不等于商家购物车已生成；没有真实结算链接时省略 `checkout_url`，并在正文说明需用户到商家页逐件下单。
