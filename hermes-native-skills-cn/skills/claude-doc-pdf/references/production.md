# PDF 制作流程（HTML 源 → 渲染 → 验收）

PDF 是 HTML 优先：写一份自包含的 HTML 源，用 WeasyPrint 或无头 Chromium 渲染成 PDF，再过验收门。源文件放交付物旁的 `.src/` 目录，渲染后保留。

## 核心规矩

- 图片内嵌进 HTML（data URI，包括 CSS `background-image`），不用外链 `http://` / `https://` / `file://` 图片引用，避免渲染时缺图。
- 照片要够打印分辨率：图实际像素小于它在页面上的渲染宽度就是糊图。源图往大里取，嵌入前压缩（照片用 JPEG）控制 data URI 体积。
- 一个概念一张对的图；宁可不用，也不拿不匹配的图凑。
- 绝不为了让抓取成功而关掉 TLS 证书校验。
- 文档要画数据图时先读同目录 `charts.md`：数字从哪来、怎么画、编码规矩都在那里。
- 事实性地图、路线、分布图用真实坐标 / 数据以脚本确定性绘制；生图工具只许画明确装饰性、虚构的图。
- 渲染前先核内容完整性：表格或目录里点名了 N 个条目，正文就要有 N 个对应小节。
- PDF 里不用 emoji：多数 PDF 字体栈会画成方框。
- 破折号等生僻字形先确认字体里有这个字、并在出图环节亲眼看到正常渲染，不假设没问题。
- 只用本机字体：命名前先 `fc-list` 核实；可靠选择是 Noto Sans / Noto Serif（含 CJK）、Liberation Sans / Liberation Serif。不依赖在线字体，也不依赖 Arial、Calibri、Times New Roman 这类微软字体。

## 修订自己生成的 PDF

PDF 是渲染产物不是源。找到 `.src/index.html`，在那里改，再走同一条渲染流程。先读现有 HTML，当前 PDF 里有的章节除非任务要求删，一律带进新一版。有意删减是正常编辑：按要求成段删，剩下的原样带过。**不是编辑的是未经要求的丢失**——凭记忆重写一份新文档顶替，或在原文件旁边再写第二个 PDF，都不许。若某个成品的 `.src/` 已丢失，明说并请用户定夺：从渲染出的 PDF 重建会静默丢掉源里有而页面没显的东西。

## HTML 搭建

1. 建 `.src/` 目录，写 `index.html`。
2. 带 DOCTYPE、`lang`、charset、viewport、说明性 `<title>`，和一个打印导向的 `<style>` 块。
3. 用户给的样式方向（原话或对话里的明确要求）落进 CSS 前，先把点名的字体映射到本机已装字体族。
4. 基线打印 CSS（按需调整）：

```css
@page { size: A4; margin: 0; }
* { box-sizing: border-box; print-color-adjust: exact; -webkit-print-color-adjust: exact; }
body { margin: 0; font-family: 'Noto Sans CJK SC', 'Noto Sans', sans-serif; }
.page { min-height: 297mm; padding: 2cm; }  /* Letter 纸改 min-height: 11in */
.card, section, figure, table { break-inside: avoid; page-break-inside: avoid; }
img { display: block; width: 100%; max-width: 100%; height: auto; max-height: 8cm; object-fit: contain; }
.card, section { display: flow-root; }
```

- 图表、地图、示意图、截图一律 `object-fit: contain`。配上 `max-height` 时若用 `cover`，图会被裁到填满盒子：坐标轴、标签、图例、边缘数据点会静默消失，而文件检查照样通过（裁过的图不溢出盒子）。`cover` 只留给有意裁切的装饰照片。
- 避免满版出血封面：照片拉满页边会拉伸小图、裁掉内容、留意外边距。默认页内主图；真要满版，源图像素必须盖得住整个页面框。

## 渲染

二选一，哪个可用用哪个：

```bash
# 路线 A：WeasyPrint（pip install weasyprint）
python3 -m weasyprint .src/index.html 成品.pdf

# 路线 B：无头 Chromium
chromium --headless --disable-gpu --no-sandbox --print-to-pdf=成品.pdf .src/index.html
```

Chromium 路线注意：它按 `@page` 规则取纸张大小；页数与分页行为与 WeasyPrint 可能略有差异，验收以实际产物为准，不以「源里写了几页」为准。

## 验收循环（强制，最多 3 轮）

每轮渲染后都跑；不过就改 `.src/index.html` 重渲染、再验。3 轮还不过，报告具体失败点请用户定夺。验收没过，绝不交付。

1. **完整性**：`pdfinfo 成品.pdf` 能读、页数与预期一致；或 PyMuPDF 打开核页数。
2. **逐页出图**：`pdftoppm -png -r 100 成品.pdf .src/validate/page`（无 poppler 时用 PyMuPDF 按页渲染 PNG）。
3. **逐页看图**，逐项核对：图片都渲染出来了；文字清晰不裁切；页边距可读；跨页间距一致；章节、表格、图形不别扭地劈在两页；该有的页眉、页脚、页码都在；字体正确、没有缺字方框；没有意外的空白页或大片空缺；封面只在有意时才满版；图与相邻内容对得上；引用与出处读起来是正常文字，没有工具标记或占位字符串。
4. **同轮回读文字**：渲染得再完美、文字读起来差也是验收失败。文案回读清单见 Muse-Word文档 的 `references/structure.md`，在同一轮做完；文案问题同样回源里改、走同一条重渲染循环。

**直接驳回**：任何一页出现空白/白色图框、文字压住别的元素、文字冲出页面——修源重渲染。缺图是构建失败不是小瑕疵，而空框不溢出容器，自动检查未必抓得到，必须靠看图。

常见修法：删掉文末多余的分页符消空白尾页；图太小读不清就抬高 `max-height` 或去掉它；边距塌陷用 `display: flow-root` 或包一层容器；封面图改用 CSS 背景；缺字体换成本机已装字体族。图片是**边缘内容缺失**而不是被分页劈开时，病因是 `object-fit: cover` 裁切，不是 `max-height`。

## 按文档类型的专属核对（只用对得上的）

- **报告 / 白皮书**：有执行摘要、页码、图表可读、表格有表头。
- **数据导出**：写明数据来源、导出时间、查询/筛选条件、记录条数；抽查源值与 PDF 对照。
- **发票 / 收据**：必填字段齐全、金额两位小数、小计/税额/总计算术对得上。
- **旅行指南**：完整地址、营业时间、费用、最近交通、电话都以可选文本呈现。
- **简历**：文字可选、阅读顺序合理；面向机器筛选（ATS）的简历用单栏。
- **手册**：有版本/日期、目录、图注，代码块保留缩进。
