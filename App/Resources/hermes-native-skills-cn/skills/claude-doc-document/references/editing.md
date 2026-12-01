# 编辑现有 Word 文档

.docx（.dotx 模板同理）是一个装着 XML 部件的 ZIP 包。按编辑要什么来选路线：

| 编辑 | 路线 |
|---|---|
| 改自己生成的文档 | 改 `.src/` 生成脚本，重新生成 |
| 改用户上传文档的普通内容 | python-docx 打开、编辑、保存 |
| 修订（红线）、批注、保格式的外科手术式修改 | 原始 XML：解包 → 改 `word/document.xml` → 重新打包（python-docx 表达不了这些） |
| 读取 / 提取内容 | 文件读取直接转文本看；需要被转换压平的结构时用 python-docx 逐段遍历 |
| 老式 .doc | 先转：`soffice --headless --convert-to docx 文件.doc`，再按上面处理 |

## 原始 XML 往返

```bash
unzip -q doc.docx -d unpacked/
find unpacked -type l -delete   # 外来 ZIP 里的条目可能是符号链接，动目录树前先清掉
# 原地编辑 unpacked/word/document.xml
(cd unpacked && rm -f ../out.docx && zip -Xr ../out.docx .)
```

- **不要给 XML 重新排版或缩进**：多出来的空白文本节点会扰动 `xml:space` 敏感内容、改变渲染。
- 必须在解包目录**内部**打包，让部件路径相对压缩包根（`word/document.xml`，不是 `unpacked/word/...`）；路径带前缀的包 Word 会拒绝打开。
- 打包前先 `rm -f` 旧输出：`zip` 是往已有压缩包里追加，你从目录树删掉的部件不删旧包就会残留。`-X` 去掉 uid/gid/时间戳附加字段。
- 用 Python 解包时，先拒绝符号链接条目和解压后会落到目标目录之外的条目，再解压。

## run 碎片化（查找替换前必读）

Word 会把肉眼一段连续文字拆进很多个 `<w:r>`（run）里（修订号、拼写检查标记、编辑历史都会切一刀），所以你在文档里能读到的短语，在 XML 里往往不是连续字符串，查找替换会**静默漏掉**。

- 做字符串编辑前，先合并相邻且 `<w:rPr>` 序列化后逐字节相同的 run（两边都没有 rPr 也算相同）；这个判据可证明不改变渲染。
- `rsid*` 属性和 `<w:proofErr>` 元素是纯元数据，可以安全剥掉。
- **绝不跨两个不同的 `<w:ins>` / `<w:del>` 包裹合并**：那会改写修订结构、把两次修订并成一次。

## 修订标记（红线）

改动的 run 包进 `<w:ins>` / `<w:del>`，每个都带 `w:id`、`w:author`、`w:date`。

- `<w:del>` 里面的文本元素是 `<w:delText>`，永远不是 `<w:t>`；域指令对应 `<w:delInstrText>`。
- 段落标记被删（`<w:pPr><w:rPr><w:del .../></w:rPr></w:pPr>`）表示「本段并入下一段」。删掉一整段＝段落标记删除 + 每个 run 都包 `<w:del>`；只做一半是另一种编辑。
- `w:rPr` 里的 `<w:del/>` 子元素必须排在其他子元素**之前**，子元素顺序是 schema 强制的。
- 驳回别人的插入：在他的 `<w:ins>` **里面**嵌你的 `<w:del>`，绝不编辑或拆掉他的包裹。恢复别人的删除：在他的 `<w:del>` 后面加你自己的 `<w:ins>`。一次修订由（类型、作者、日期、文本）认定，改写别人的包裹会被读成一次全新修订。
- 最常见的静默失败：改动落在任何包裹**之外**——接受视图里看不见、哪里都没记录。红线改完后，回读 XML，逐处确认与原文的每个文本差异都落在你署名的 `<w:ins>` / `<w:del>` 里。正文之外，页眉、页脚、脚注是独立部件，动过就分开检查。

要交一份全部接受修订的干净版：用 LibreOffice 无头模式跑宏派发 `.uno:AcceptAllTrackedChanges`，再解包产物 grep 确认没有 `w:ins` / `w:del` 残留。两个坑：soffice 存完可能挂住（超时不等于失败，看产物内容不看退出码）；一个被整段删除的段落若后面跟空段落，可能留下一个空段，自动编号时显示成游离的空项目符号——那是接受视图的假象，段落删除要在 XML 层判定。

## 批注

批注横跨六处互相咬合的位置：`word/comments.xml`、`word/commentsExtended.xml`、`word/commentsIds.xml`、`word/commentsExtensible.xml`，它们在 `word/_rels/document.xml.rels` 里的四条 Relationship，以及 `[Content_Types].xml` 里的四条 Override。ID 链：`w:comment` 带 `w:id` 和段落的 `w14:paraId`；commentsExtended 以 paraId 为键；commentsIds 把 paraId 映射到 `durableId`；commentsExtensible 以 durableId 为键。

- 只有部件什么都不显示：必须在正文锚定 `<w:commentRangeStart w:id="N"/>` … `<w:commentRangeEnd w:id="N"/>`，外加一个带 `<w:commentReference w:id="N"/>` 的 run。范围标记是 `<w:p>` 的直接子元素，绝不放进 `<w:r>` 里。
- 回复的 `w15:commentEx` 用 `w15:paraIdParent` 指向父批注的 paraId，其标记嵌在父批注范围之内。
- ID 上限：`w14:paraId` 是小于 `0x80000000` 的十六进制，`durableId` 小于 `0x7FFFFFFF`；用 `randint(0, 0x7FFFFFFE)` 按 `%08X` 格式化生成。durableId 在 `numbering.xml` 里是十进制、其他地方是十六进制。
- 每个新部件的根元素一开始就声明完整的 Word 命名空间集（加 `mc:Ignorable`），免得后加的子元素撞上未声明前缀。

## 验证

每次编辑收尾都走技能 Muse-交付验收 的渲染门：LibreOffice 转 PDF → pdftoppm 出图 → 逐页看图再交付。
