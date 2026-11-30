# 处理现有 PDF（读取、重组、填表）

对象是用户已经有的 PDF（上传的、附件里的）。新做一份 PDF 交付物仍走 HTML 源渲染，本文件只管对现成 PDF 文件动手。

工具基线：poppler 工具（`pdftotext`、`pdftoppm`、`pdfimages`、`pdfunite`、`pdfseparate`、`pdfinfo`）；结构级操作用 pypdf（`pip install pypdf`，用到时再装）。

| 任务 | 路线 |
|---|---|
| 读文本 | 文件读取直接转文本；需要逐词坐标时 `pdftotext -bbox-layout` 输出 XML |
| 看页面 | `pdftoppm -png -r 150 文件.pdf page` 后看图；`-f N -l M` 限定页段，细字用 `-r 300` |
| 列 / 抽内嵌图片 | `pdfimages -list 文件.pdf`；`pdfimages -all 文件.pdf out/img` |
| 合并 | `pdfunite a.pdf b.pdf out.pdf` |
| 拆分 / 抽页段 | `pdfseparate -f 2 -l 5 文件.pdf page-%d.pdf`，再 `pdfunite` 拼回保留页 |
| 填表、盖章叠加、裁剪、已知密码解密 | pypdf |

**抽文本永远证明不了版式**：凡涉及视觉的事（对齐、谁挨着谁、值有没有真落进框里），看渲染出的页面图，不看抽出的文本。

## 填表

先确认这份 PDF 有没有真可填字段（AcroForm），而且**两套表示都要查**：规范的 `/AcroForm/Fields` 字段树，和每页的 `/Widget` 注释（顺 `/Parent` 与 `/Kids` 找）。一个部件可能靠外观流画出值、而规范字段缺失或存着旧值，所以渲染干净证明不了填对了。

```python
from pypdf import PdfReader
reader = PdfReader("form.pdf")
fields = reader.get_fields()  # 规范字段树
widgets = [
    annot
    for page in reader.pages
    for annot in (page.get("/Annots") or [])
    if annot.get_object().get("/Subtype") == "/Widget"
]
```

**有可填字段时**：默认保持可交互交付；只有用户明确要静态成品才压平（flatten），签过名的 PDF 没有明确决定绝不压平。保留源 PDF；用户可能再改表单时，未压平的版本也留一份。写值前先看每个字段的类型与可选状态：文本字段填字符串；复选框必须设成它自己的勾选导出值（先读字段状态：`/Off` 是未勾，另一个状态——常是 `/Yes` 或 `/On`——才是勾选）；单选组填它某个选项的导出值。

`reattach_fields()` 只在预期字段确实从 `get_fields()` 缺失时才调用，绝不当例行修复：它的孤儿判据是「带 `/FT` 却不在顶层 `/Fields` 数组里的部件」，它不顺 `/Kids` 找，所以在结构良好的表单上，它会把本来挂得好好的子部件（比如每个单选项）追加到根 `/Fields`，交出一个违反规范的字段树，而值检查还看不出来。若某部件与规范字段同名、却是无 `/Parent` 关系的两个独立对象，两边都不要 reattach：报告这个歧义，或改交压平的静态成品。

两个已验证的 pypdf 压平坑：单选组的各子项共用一个压平外观名，压平后每个位置都画成第一个子项的样子，选择被静默丢掉；预绘制遍历会在没有 `/AP` 的 `/Btn` 部件上崩溃（表单带 `NeedAppearances` 出厂时这合法）。只压平「没有单选组、且所有按钮都带 `/AP`」的表单；否则交可交互版并说明原因。

填值骨架（要点）：

```python
from pypdf import PdfReader, PdfWriter
from pypdf.generic import NameObject

writer = PdfWriter()
writer.clone_document_from_reader(PdfReader(input_pdf))
fields = writer.get_fields() or {}
if set(expected_values) - set(fields):
    writer.reattach_fields()  # 只捞真正成孤儿的部件
    fields = writer.get_fields() or {}
missing = set(expected_values) - set(fields)
if missing:
    raise ValueError(f"修复后仍缺字段: {sorted(missing)}")

values = dict(expected_values)
if flatten:
    # 先把已有值都画出来，再移除下面的部件
    values = {
        name: field.get("/V", "/Off" if field.get("/FT") == "/Btn" else "")
        for name, field in fields.items()
    } | expected_values

# auto_regenerate=None 表示不动输入的 NeedAppearances 标志；
# 传 True/False 都会覆写它，清掉它可能让没动过的预填值在严格阅读器里不渲染
writer.update_page_form_field_values(None, values, auto_regenerate=None, flatten=flatten)
if flatten:
    # flatten=True 只画外观，部件还在，要再手动移除
    writer.remove_annotations(subtypes="/Widget")
    writer.root_object.pop(NameObject("/AcroForm"), None)
with open(output_pdf, "wb") as stream:
    writer.write(stream)
```

**在重新打开的产物上验证，不在 writer 上验证**。可交互版：每个预期字段在 `get_fields()` 里存在且 `/V` 正确；每页部件的有效值（自己的 `/V` 或继承自 `/Parent` 的）一致；每个更新过的部件有非空的 `/AP` `/N` 外观；根 `/Fields` 里没有任何条目带 `/Parent`（子部件被提拔到根就是上面说的 reattach 污染）。然后逐页出图看有没有过期或裁切的外观。`NeedAppearances` 和干净的 PNG 都证明不了逻辑字段数据更新了，重开后的字段树才算数。压平版：`/Widget` 注释为零、`/AcroForm` 字段树不存在，且每个值——尤其单选的选择——都真实出现在渲染页上。

**没有可填字段时**：表单只是页面内容，把文字盖上去：

1. 定位每个空格：`pdftotext -bbox-layout` 给出每个标签的精确坐标（原点左上，单位 PDF 点），填写区从标签结束处起到下一个标签或横线。扫描件没有文本层时，高分辨率出图看图，用裁剪框死小区域定位置；像素按「页尺寸 ÷ 图尺寸」的比例换算回点。
2. 造透明覆盖层：按页做与 PDF 页面同尺寸的 HTML，值绝对定位，走 PDF 制作流程渲染成覆盖层 PDF。
3. 用 pypdf 盖章：每页 `page.merge_page(overlay_page)` 后写出。
4. 逐页出图验证；文字落在错行或压住标签，是坐标要修，不是路线要换。

不知道的答案不要猜着往表单上填：任务给了什么填什么，其余留空。

## 加密或损坏的输入

用户给了密码的加密文件用 `PdfReader.is_encrypted` + `reader.decrypt(password)` 处理；用户没有的密码绝不尝试绕过。poppler 判定文件损坏时，如实说明并请用户重新导出，不手工修二进制。

## 验证

任何产出或改动过的 PDF 收尾都走技能 Muse-交付验收：pdftoppm 逐页出图、逐页看图后再交付。
