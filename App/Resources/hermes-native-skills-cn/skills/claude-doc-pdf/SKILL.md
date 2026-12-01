---
name: Muse-PDF文档
description: 制作与处理PDF文件，用户要PDF成品或改、合并、拆分现有PDF时用。
---

# PDF 文档

核心做法：PDF 以 **HTML + 打印 CSS** 为源，渲染成 PDF。源文件保留在交付物旁的 `.src/` 目录，是每次修订的唯一依据；PDF 永远重新渲染生成，绝不直接修补二进制。处理用户已有的 PDF 是另一条线，走 `references/existing-pdf.md`。

## 触发边界

- 适用：新建 PDF 交付物（报告、手册、指南、单页、可打印文档）；修订自己以前生成的 PDF；读取、合并、拆分、提取、填表现有 PDF（含可填表单）。
- 不适用：Word（Muse-Word文档）、表格（Muse-表格制作）、幻灯片（Muse-演示文稿）。

## 依赖与开通条件

- 渲染二选一：`pip install weasyprint`（纯 pip 路线，HTML/CSS 直接出 PDF）；或机器上装有 Chromium/Chrome 时用无头打印（`chromium --headless --print-to-pdf`）。都没有且装不上时如实告知，先交 HTML 源稿。
- 验收工具：poppler-utils（`pdfinfo`、`pdftoppm`、`pdftotext`）优先；缺失时 `pip install pymupdf` 用它出图与抽文本降级验收。
- 处理现有 PDF：`pip install pypdf`。
- 画图表：`pip install matplotlib`（见 `references/charts.md`）。
- 字体：只用本机已装字体，先 `fc-list` 核实再写进 CSS；不依赖在线字体与微软字体。中文字体优先 Noto Sans CJK / Noto Serif CJK。

## 执行流程

1. **先列大纲**（文字型文档）：每节一句主张 + 来源，方法同 Muse-Word文档 的 `references/structure.md`。
2. **写 HTML 源**：放 `deliverables/.src/<名字>/index.html`，产物放 `deliverables/<名字>.pdf`；分页、基线 CSS、图片内嵌等细则见 `references/production.md`。
3. **渲染**：按制作流程渲染出 PDF，渲染报错先修源，不绕路凑产物。
4. **验收（按技能 Muse-交付验收 的门禁，最多循环 3 轮）**：查 PDF 完整性与页数 → 逐页光栅化成 PNG → **逐页看图**查溢出、空白页、字体方框、图表错位 → 同一轮回读文字对照大纲。任一门不过就改源重渲染，不带病交付。
5. **交付**：给文件路径 + 2–3 句摘要 + 按文档类型该核对的要点结果（如发票的金额合计），不把全文倒进对话。

## 输出规范

- 按文档**类型**的设计惯例做，不套通用报告模板：发票、表单、学术纸面默认纯白底、无装饰色带；品牌型文档才用强调色（细则见 `references/visual.md`）。
- 全篇一个设计系统：字体、间距尺度、同类元素处理方式全程一致；留白是系统的一部分，放不下就砍内容，不砍间距。
- 正文 ≥10pt、任何文字不小于 8pt；内容距纸边至少 12mm。
- 图片用内嵌（data URI 或本地文件），照片分辨率要够打印；图表、地图等事实图形由真实数据确定性生成，绝不用生图工具画数据图。

## 失败与降级

- 渲染链装不上：交 HTML 源稿 + 说明，明确告知未生成 PDF，不假装完成。
- 无验收工具：至少用 PyMuPDF 抽文本核对完整性，并明确告知用户「未做逐页视觉验收」。
- 修订时 `.src/` 源丢失：明说源已丢、从成品重建会丢内容，请用户定夺，不默默重写一份新文档顶替。

## 自检清单

- [ ] HTML 源已留在 `.src/`，PDF 由源重新渲染
- [ ] 字体均为本机已装并经 fc-list 核实
- [ ] 逐页看过 PNG，无溢出、空白页、方框字
- [ ] 文字回读对照大纲，无占位符残留
- [ ] 按文档类型核对过专属要点（金额、页数、字段等）
- [ ] 交付说明写清验收范围与缺口
