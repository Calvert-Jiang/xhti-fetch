# XHTI Fetch（星晖下载）

XHTI Tools 系列的第一个工具：一个**多内核**的视频 / 图集 / 文件下载器，支持 Windows 和 macOS。

粘贴链接就能下，不用选内核：程序按网址自动挑最合适的下载程序，一个失败了自动换下一个。

## 功能

- **多内核自动切换**：yt-dlp、lux、gallery-dl、N_m3u8DL-RE、aria2，按网址自动选，失败自动换下一个
- **内置浏览器登录**：在软件里登录网站，点「保存登录」，以后下载自动带上登录状态（例如 B站高清）
- **嗅探**：在内置浏览器里播放视频，自动列出页面里的视频地址（m3u8 / mp4 等）
- **网站规则**：给特定网站指定内核顺序、账号和额外参数
- **一键安装 / 更新内核**：都从各自的官方 GitHub 发布页下载
- 同画质下优先 H.264（剪辑软件和 Windows 播放器兼容性更好）；装了 aria2 时 yt-dlp 自动多线程下载
- 剪贴板里有链接时自动提示

## 下载

到 [Releases](../../releases) 下载 Windows 安装包（`-setup.exe`）或免安装版（`-portable.zip`）。

第一次打开后，到「设置 → 内核」点「全部安装 / 更新」。

## 开发

```bash
flutter pub get
flutter run -d macos     # macOS 需要 CocoaPods
dart analyze lib
```

Windows 安装包由 GitHub Actions（`.github/workflows/build-windows.yml`）打包：推送 `v*` 标签或手动运行。

## 说明

- 请只下载你有权保存的内容，仅供个人学习和参考，不要重新上传或用于商业用途。
- 本工具不会、也不能破解带 DRM 加密的内容（如会员正片）。
- 登录信息（Cookie）只保存在你自己的电脑上，不会上传到任何地方。
- 各下载内核是独立的开源程序，按需从官方发布页下载、单独调用，版权和许可归原作者：
  yt-dlp（Unlicense）、lux（MIT）、gallery-dl（GPL-2.0）、N_m3u8DL-RE（MIT）、aria2（GPL-2.0）、FFmpeg（LGPL-2.1）。

---

星晖科创 XHTI · [www.xhti.com.cn](https://www.xhti.com.cn)
