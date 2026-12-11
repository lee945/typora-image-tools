# Typora Image Tools

给 Typora 加两个实用功能：

- **双击图片 → 全屏查看器**：滚轮以鼠标光标为中心缩放，按住拖动平移，`1:1` / `适应` / `Esc` / 双击关闭。
- **单击图片选中 → `Ctrl+C` 复制原图**：剪贴板里是图片位图，不再复制 `![](xxx)` 这种 Markdown 文本。

![查看器效果](docs/preview-viewer.png)

> 这是一个**非官方**本地扩展。Typora 目前没有公开插件 API，本项目通过
> `resources/window.html` 注入一个 CSS 和一个 JS 来实现；安装脚本会备份原文件，
> 升级 Typora 后重新运行安装脚本即可。

## 功能

- 双击正文图片打开全屏查看器
- 滚轮缩放**跟随光标位置**（不会只往左上角放大）
- 按住左键拖动平移
- `1:1`、`适应窗口`、右上角 `×`
- 双击画面 / `Esc` 关闭
- 单击图片出现蓝色描边，`Ctrl+C` 复制图片位图
- 选中文字时仍然是普通文字复制，不会误触发图片复制
- 兼容明暗主题，纯 CSS + 原生 JS，零运行时依赖

## 兼容性

- Typora **1.9.5** 已实测通过
- 其他 Typora 1.x 版本理论上可用；安装脚本会校验 `window.html` 里是否存在
  `</head>` 和 `appsrc/window/frame.js`
- 安装脚本面向 **Windows 10/11**（PowerShell 5.1+）
- macOS 可参考“手动安装”，但未做完整测试

## 安装

### 方式 A：下载 Release（推荐）

1. 完全退出 Typora。
2. 下载 `typora-image-tools-vX.Y.Z.zip` 并解压。
3. 双击 `install.cmd`。
4. 重新启动 Typora。

如果提示权限不足，右键 `install.cmd` → **以管理员身份运行**，或在该目录打开
PowerShell：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\install.ps1
```

安装脚本会自动从注册表、运行中的 Typora 进程、常见安装目录和各磁盘的
`Program Files` 中查找 Typora。也可以手动指定：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\install.ps1 -TyporaPath "D:\Program Files\Typora"
```

可选参数：

| 参数 | 说明 |
| --- | --- |
| `-TyporaPath <目录>` | 手动指定 Typora 安装目录 |
| `-Force` | Typora 正在运行时也继续（下次启动生效） |
| `-SkipBackup` | 不备份 `window.html`（不推荐） |

### 方式 B：从源码安装

```powershell
git clone <你的仓库地址>
cd typora-image-tools
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/install.ps1
```

### 方式 C：手动安装（macOS / 自定义）

1. 把 `src/image-tools.js`、`src/image-tools.css` 复制到
   `<Typora>/resources/extend/typora-image-tools/`。
2. 编辑 `<Typora>/resources/window.html`：
   - 在 `</head>` 前加入：
     ```html
     <link rel="stylesheet" href="./extend/typora-image-tools/image-tools.css" crossorigin="anonymous">
     ```
   - 在包含 `appsrc/window/frame.js` 的 `<script>` 后面加入：
     ```html
     <script type="text/javascript" src="./extend/typora-image-tools/image-tools.js" defer="defer"></script>
     ```
3. 重启 Typora。

## 使用

| 操作 | 效果 |
| --- | --- |
| 双击正文图片 | 打开全屏查看器 |
| 滚轮 | 以光标所在位置为中心缩放 |
| 按住左键拖动 | 平移图片 |
| `1:1` | 原始像素大小并居中 |
| `适应` | 完整缩放到窗口内 |
| 双击画面 / `Esc` / `×` | 关闭查看器 |
| 单击图片 | 选中图片（蓝色描边） |
| `Ctrl+C` | 复制图片位图 |

复制后可以直接粘贴到微信、QQ、Word、PPT、画图等支持图片剪贴板的应用。

## 测试

用 Typora 打开 [test/test.md](test/test.md)，按文档里的检查项逐项测试。测试图包括：

- 带网格和标记点的大图（验证光标锚定缩放）
- 小图（验证不会被强制放大）
- 长图 / 宽图 / 透明 PNG
- GIF（验证已知限制）

## 卸载

```powershell
.\uninstall.cmd
```

或：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/uninstall.ps1
```

默认只移除 `window.html` 里的 CSS/JS 注入行，保留插件文件和备份，方便重装。

| 参数 | 说明 |
| --- | --- |
| `-RemoveFiles` | 连同 `resources/extend/typora-image-tools` 一起删除 |
| `-RestoreBackup` | 直接恢复安装前的 `window.html` 备份（会覆盖安装后的其他修改） |
| `-TyporaPath <目录>` | 手动指定 Typora 安装目录 |
| `-Force` | Typora 正在运行时也继续 |

## 工作原理

安装后目录结构：

```text
<Typora>/
├─ resources/
│  ├─ window.html                     ← 注入 2 个标记块
│  └─ extend/
│     └─ typora-image-tools/
│        ├─ image-tools.js
│        ├─ image-tools.css
│        ├─ install-info.txt
│        └─ backups/
│           ├─ window.html.<时间戳>.bak
│           └─ window.html.pristine.bak
```

`window.html` 中注入的内容带注释标记，安装脚本可重复运行而不会重复插入：

```html
<!-- typora-image-tools:begin css -->
<link rel="stylesheet" href="./extend/typora-image-tools/image-tools.css" crossorigin="anonymous">
<!-- typora-image-tools:end css -->

<!-- typora-image-tools:begin js -->
<script type="text/javascript" src="./extend/typora-image-tools/image-tools.js" defer="defer"></script>
<!-- typora-image-tools:end js -->
```

插件不启动后台进程、不联网、不收集数据。

## 常见问题

### 双击图片没有任何反应

1. 确认已完全退出并重新启动 Typora。
2. 检查 `<Typora>\resources\window.html` 是否包含 `typora-image-tools:begin js`。
3. 重新运行 `install.cmd`。
4. Typora 升级/重装会覆盖 `window.html`，重新安装即可。

### 单击图片后 Ctrl+C 还是 Markdown

- 确认使用的是 **v1.0.0 或更高版本**。
- 单击图片后应出现蓝色描边；没有描边说明点到的不是正文图片。
- 如果当前有文字选区，插件会按文字复制；这是为了避免误伤普通复制。
- 网络图片受跨域限制时可能退回 Markdown 复制。

### 安装时提示没有写入权限

右键 `install.cmd` → 以管理员身份运行，或使用管理员 PowerShell。

### Typora 启动报错 / 想完全恢复

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/uninstall.ps1 -RestoreBackup
```

或手动把 `resources/extend/typora-image-tools/backups/window.html.pristine.bak`
复制回 `resources/window.html`。

## 已知限制

- 复制的是图片像素，不是磁盘上的原文件；粘贴到资源管理器不会得到文件副本。
- GIF 复制到 Windows 剪贴板可能变成静态 PNG，也可能退回 Markdown 复制。
- 网络图片如果受 CORS 限制，可能无法复制位图。
- Typora 升级/重装可能覆盖 `window.html`。
- 不是官方插件，不保证未来 Typora 版本一定兼容。

## 开发

```text
src/image-tools.js       查看器 + 复制原图逻辑
src/image-tools.css      查看器 / 选中样式
scripts/_common.ps1      路径检测、注入、备份等公共逻辑
scripts/install.ps1      安装
scripts/uninstall.ps1    卸载
scripts/build.ps1        生成 Release 压缩包
test/test.md             测试文档
test/assets/             测试图片
plugin.json              插件元数据
```

构建发布包：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/build.ps1
```

输出：

```text
dist/typora-image-tools-v1.0.0.zip
dist/typora-image-tools-v1.0.0.zip.sha256
```

发布新版本：

1. 修改 `plugin.json` 和 `package.json` 里的 `version`
2. 更新 `CHANGELOG.md`
3. 提交并打 tag：`git tag v1.0.0 && git push origin v1.0.0`
4. GitHub Actions 会自动构建并上传 Release 压缩包

## English

Typora Image Tools is an unofficial local extension for Typora:

- Double-click an image to open a fullscreen viewer with **cursor-anchored wheel
  zoom**, drag-to-pan, `1:1`, fit-to-window, and double-click / `Esc` to close.
- Click an image and press `Ctrl+C` to copy the **actual bitmap** instead of
  Markdown syntax.

Install on Windows: close Typora, download the release zip, run `install.cmd`,
then restart Typora. Uninstall with `uninstall.cmd`. See the Chinese sections
above for manual installation and troubleshooting.

## License

[MIT](LICENSE)
