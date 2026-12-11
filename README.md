# MacPad

轻量、圆润、原生体验的 **Mac 版 Notepad--**（纯原生 Swift + macOS WebKit 构建，打包仅 ~12 MB，全离线运行）。

**直接读写原文件**（不建 Vault、不拷副本），兼顾 **百兆~GB 级大文件极速阅读/流式批量替换** 与 **Markdown 全结构离线渲染及一键导出**。

## 核心特性

- **原生多标签 & Finder 深度集成**：单窗口多标签页（`⌥⌘←` / `⌥⌘→` 切换）、拖入文件即开、外部修改自动监测提醒；原生注册常见文本/代码后缀，Finder 右键「打开方式」立即可见。
- **大文件极速模式（> 8 MB 自动启用）**：基于原生 Swift `mmap` 行索引 + AppKit 虚拟滚动表格，24 MB（25 万行）文件索引仅需 ~9 ms，支持日志着色、跳至末尾（Tail）、行号跳转（`⌘L`）、双击行内编辑，以及低内存流式 **「全部替换并保存」**。
- **Markdown 全结构离线渲染 & 导出**：
  - 顶栏一键切换 **编辑 / 分栏 / 预览**（`⌘1` / `⌘2` / `⌘3`），左侧侧边栏支持目录大纲（TOC）点击跳转与同目录文件浏览。
  - 全离线支持 GFM 表格、任务列表、脚注、YAML Frontmatter、GitHub Callout 提示框、**Mermaid 流程图/时序图/ER 图（点击放大）**、**LaTeX 数学公式（KaTeX）**、代码块高亮与一键复制、本地相对路径图片。
  - 支持一键 **导出 PDF**、**导出 Word（`.docx`，含表格/代码块与 Mermaid 图嵌入）**、**导出独立 HTML**、**复制带格式富文本**（直接粘贴至微信 / 飞书 / 钉钉 / Word）。
- **多文件类型与 Notepad-- 常用工具**：
  - 支持 `.md` / `.json` / `.yaml` / `.xml` / `.html` / `.sql` / `.csv` / `.log` / `.js` / `.ts` / `.py` / `.java` / `.go` / `.rs` / `.c` / `.cpp` / `.css` / `.sh` / `.ini` / `.txt` 等（`.csv` 支持表格预览，`.html` 支持实时预览）。
  - 查找 / 替换 / 全部替换 / 底部「查找全部」结果列表（支持区分大小写、全词匹配、正则表达式）。
  - 自动识别并切换 **UTF-8 / UTF-8 BOM / GB18030(GBK) / UTF-16 LE/BE / ISO-8859-1** 编码与 **LF / CRLF / CR** 换行符。
  - 内置工具箱：JSON 格式化/压缩、XML 格式化、行升序/降序排序、去除重复行、删除空行、去行尾空格、大小写转换、Base64 / URL 编解码。

## 从源码构建安装

### 环境要求
- macOS 14.0+（Apple Silicon / Intel）
- Xcode 或 Xcode Command Line Tools（Swift 5.9+）
- [Bun](https://bun.sh/)（用于打包离线前端资源）

### 一键构建并安装到 `/Applications/MacPad.app`

```bash
git clone https://github.com/liuhaijun-kevin/MacPad.git
cd MacPad
./scripts/package_app.sh
```

### 运行单元测试

```bash
swift test -c release
```

## 开源协议

[MIT License](./LICENSE)
