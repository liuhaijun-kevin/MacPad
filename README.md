# MacPad

> 轻量、圆润、原生体验的 **Mac 版 Notepad--** —— 纯原生 Swift + macOS WebKit 构建，安装包仅几 MB，全离线运行。

**直接读写原文件**（不建 Vault、不拷副本），同时兼顾 **百兆~GB 级大文件极速阅读与流式批量替换**、**多编码切换**，以及 **Markdown 全结构离线渲染与一键导出（PDF / Word / HTML / 富文本）**。

---

## 核心特性

### 1. 原生多标签 & 直接编辑原文件
- **零副本管理**：双击或拖入任意文件直接读写原文件，外部程序（如 Git / IDE）修改文件时自动弹窗提示重新加载。
- **单窗口多标签页**：类 Notepad-- 流畅标签体验，支持 `⌥⌘←` / `⌥⌘→` 切换标签页、右键显示所在目录 / 复制路径 / 关闭其他或右侧标签。
- **Finder 原生集成**：完整声明 `.md` / `.txt` / `.log` / `.json` / `.yaml` / `.xml` / `.html` / `.sql` / `.csv` / `.sh` / `.py` / `.java` / `.js` / `.ts` 等常见后缀，Finder **右键 → 打开方式** 中直接可见。

### 2. 大文件极速模式（> 8 MB 自动启用）
- 基于原生 Swift `mmap` 内存映射行索引 + AppKit 虚拟滚动列表，只渲染当前屏幕可见行，百兆日志秒开不卡顿。
- 支持 **日志级别着色**（`ERROR` / `WARN` / `INFO` / `DEBUG`）、跳至顶部 / 末尾（Tail）、行号跳转（`⌘L`）、双击任意行行内编辑（`⌘S` 原子保存）。
- 支持大小写 / 全词 / 正则全文查找，以及低内存流式 **「全部替换并保存」**（写临时文件后原子覆盖，防写坏原文件）。

| 24 MB / 25 万行日志 Release 实测（Apple Silicon） | 耗时 |
| --- | --- |
| 打开并建立全文行索引 | **0.009 秒** |
| 全文关键词查找（500 处命中） | **0.011 秒** |
| 流式全部替换 + 原子写盘 + 重建索引 | **0.26 秒** |

### 3. Markdown 全结构离线渲染 & 一键导出
- 顶栏一键切换 **编辑 / 分栏 / 预览**（`⌘1` / `⌘2` / `⌘3`），支持左右分栏同步滚动、左侧目录大纲（TOC）点击跳转。
- **全离线支持**：GFM 表格、任务列表、脚注、YAML Frontmatter 属性卡片、GitHub 提示框（`[!NOTE]` / `[!TIP]` / `[!WARNING]` 等）、**Mermaid 流程图/时序图/ER 图（点击放大）**、**LaTeX 数学公式（KaTeX）**、代码块高亮与一键复制、本地相对路径图片。
- **四种一键导出**：
  - **导出 PDF**（保留排版、表格、公式与 Mermaid 图）
  - **导出 Word（`.docx`）**（原生生成标准 Word 文档，支持标题层级、带边框表格、代码块与 Mermaid 高清图嵌入）
  - **导出独立 HTML**（单文件离线可分享）
  - **复制带格式富文本**（写入系统剪贴板，可直接 `⌘V` 粘贴到微信 / 飞书 / 钉钉 / Word）

### 4. 多格式支持 & Notepad-- 常用工具箱
- 支持 **19 种语言/文本格式**高亮与折叠；`.csv` / `.tsv` 支持表格预览，`.html` 支持实时预览。
- **查找 / 替换 / 全部替换 / 查找全部**：支持区分大小写（`Aa`）、全词匹配（`W`）、正则表达式（`.*`），底部面板集中展示全部命中行并点击定位。
- **多编码与换行符**：自动识别并支持状态栏一键切换 **UTF-8 / UTF-8 BOM / GBK(GB18030) / UTF-16 LE/BE / ISO-8859-1**（支持「重新读取」与「转换保存」）及 **LF / CRLF / CR** 换行符。
- **内置文本工具**：JSON 格式化 / 压缩、XML 格式化、行升序 / 降序排序、去除重复行、删除空行、去除行尾空格、大小写转换、Base64 / URL 编解码。

---

## 安装与使用

### 方式一：直接下载安装包（推荐，无需开发环境）

前往本仓库右侧 **[Releases](https://github.com/liuhaijun-kevin/MacPad/releases)** 下载最新版本（支持 **Apple Silicon M 系列 + Intel Mac**，需 macOS 14.0+）：

#### 使用 `.dmg` 安装镜像
1. 双击打开 `MacPad-v1.0.0-macOS-universal.dmg`；
2. 将 **`MacPad.app`** 拖入右侧的 **`Applications`（应用程序）** 文件夹。

#### 使用 `.zip` 压缩包
1. 双击解压 `MacPad-v1.0.0-macOS-universal.zip`（或终端执行 `ditto -x -k MacPad-v1.0.0-macOS-universal.zip /Applications`）；
2. 将解压出的 **`MacPad.app`** 拖入「应用程序」文件夹。

#### ⚠️ 首次打开提示「已损坏，无法打开」或「无法验证开发者」怎么办？
由于开源项目未使用付费的 Apple 开发者公证证书签名，macOS 会给网上下载的应用加上隔离属性。将 `MacPad.app` 放入「应用程序」后，打开终端执行以下**一行命令**解除隔离即可正常打开：

```bash
xattr -cr /Applications/MacPad.app
```

> **设为 `.md` 默认打开应用（可选）**：在访达（Finder）中选中任意 `.md` 文件 → 按 `⌘I`（显示简介）→ 展开「打开方式」选择 **MacPad** → 点击 **「全部更改…」**。

---

### 方式二：从源码编译安装

#### 环境要求
- macOS 14.0+
- Xcode 或 Xcode Command Line Tools（Swift 5.9+）
- [Bun](https://bun.sh/)（用于打包离线前端资源）

#### 构建并安装到 `/Applications/MacPad.app`

```bash
git clone https://github.com/liuhaijun-kevin/MacPad.git
cd MacPad
./scripts/package_app.sh
```

#### 构建分发用通用安装包（`.dmg` + `.zip`）

```bash
./scripts/package_release.sh 1.0.0
# 产物输出至 dist/MacPad-v1.0.0-macOS-universal.dmg 与 .zip
```

#### 运行单元测试

```bash
swift test -c release
```

---

## 常用快捷键

| 功能 | 快捷键 |
| --- | --- |
| 新建 Markdown / 纯文本标签页 | `⌘N` / `⇧⌘N` |
| 打开文件 / 保存 / 另存为 | `⌘O` / `⌘S` / `⇧⌘S` |
| 关闭当前标签页 | `⌘W` |
| 切换上一个 / 下一个标签页 | `⌥⌘←` / `⌥⌘→` |
| 查找 / 查找与替换 | `⌘F` / `⌥⌘F` |
| 跳转到指定行 | `⌘L` |
| 切换「编辑 / 分栏 / 预览」视图 | `⌘1` / `⌘2` / `⌘3` |
| 显示 / 隐藏左侧边栏 | `⌘B` |
| 切换自动换行 | `⌥Z` |
| 放大 / 缩小 / 重置字体 | `⌘+` / `⌘-` / `⌘0` |

---

## 开源协议

[MIT License](./LICENSE)
