# Changelog

## [1.0.0] - 2026-12-11

### Added

- 双击正文图片打开全屏查看器。
- 滚轮以鼠标光标所在位置为锚点缩放。
- 按住左键拖动平移图片。
- `1:1`、`适应窗口`、`×` 关闭按钮。
- 双击画面 / `Esc` 关闭查看器。
- 单击图片选中，`Ctrl+C` 复制图片位图（而不是 Markdown）。
- 复制文字时不会误触发图片复制。
- PowerShell 安装 / 卸载脚本，自动检测 Typora 安装目录。
- `window.html` 幂等注入和备份机制。
- 发布压缩包构建脚本与 GitHub Release 工作流。

### Fixed

- 点击图片时 Typora 会把图片的 alt 文本一起选中，导致 `Ctrl+C` 复制成
  `![说明](路径)`。现在只要 DOM 选区完全落在图片容器内，就优先复制图片位图。

### Known limitations

- 网络图片受跨域限制时可能退回 Markdown 复制。
- GIF 复制到 Windows 剪贴板可能变成静态 PNG，或退回 Markdown 复制。
- 复制的是像素，不是磁盘上的原文件。
- Typora 升级/重装可能覆盖 `window.html`，需要重新运行安装脚本。
