# XHTI Fetch（星晖下载）

XHTI Tools 系列的第一个工具：一个**多内核**的视频 / 图集 / 文件下载器，支持 Windows、macOS 和 Linux。

粘贴链接就能下，不用选内核：程序按网址自动挑最合适的下载程序，一个失败了自动换下一个。

## 功能

- **多内核自动切换**：按网址自动选内核，失败自动换下一个（见下面的「使用的内核」）
- **内置浏览器登录**：在软件里登录网站，点「保存登录」，以后下载自动带上登录状态（例如 B站高清）
- **嗅探**：在内置浏览器里播放视频，自动列出页面里的视频地址（m3u8 / mp4 等）
- **合集与 UP 主**：合集、分 P、B站 UP 主主页先列出全部视频，勾选要下载的
- **文档存 PDF**：把百度文库等网页上显示出来的文档保存成 PDF。只保存你能免费查看的部分，存下的文档仅供个人学习；遇到需要登录或付费才能查看的内容会停下，不会绕过
- **网站规则**：给特定网站指定内核顺序、账号和额外参数
- **一键安装 / 更新内核**：都从各自的官方 GitHub 发布页下载
- **画质、编码、整个列表**：在链接框下面选，选过会记住；编码默认 H.264（剪辑软件和 Windows 播放器兼容性最好），也可以选 H.265、AV1 或不限
- **画面声音分开的视频**（B站等）：浏览器插件按清晰度列出，下载后自动合并成一个 mp4
- 剪贴板里有链接时自动提示

## 使用的内核

XHTI Fetch 本身不解析网站，真正下载的是下面这些开源程序；程序按网址自动挑，一个失败了换下一个，每个任务旁边会显示用的是哪个。

| 内核 | 负责什么 | 什么时候用 | 许可 |
| --- | --- | --- | --- |
| [yt-dlp](https://github.com/yt-dlp/yt-dlp) | 解析视频网站，支持上千个网站 | 大多数网站的第一选择；B站也先用它（不登录也能拿 1080P） | Unlicense |
| [lux](https://github.com/iawia002/lux) | 解析国内视频网站 | 抖音、西瓜、优酷、爱奇艺、微博等国内网站优先用它 | MIT |
| [gallery-dl](https://github.com/mikf/gallery-dl) | 下载图集 | Pixiv、Pinterest、ArtStation 等图片网站 | GPL-2.0 |
| [N_m3u8DL-RE](https://github.com/nilaoda/N_m3u8DL-RE) | 下载 m3u8 / mpd 流 | 链接是 `.m3u8`、`.mpd`，或在网页里嗅探到这类地址 | MIT |
| [aria2](https://github.com/aria2/aria2) | 多线程下载文件 | 直接的文件链接（`.mp4`、`.zip` 等）；也给 yt-dlp 加速 | GPL-2.0 |
| [aria2-next](https://github.com/AnInsomniacy/aria2-next) | 和 aria2 一样 | Mac、Linux 安装包里代替 aria2（aria2 官方只出 Windows 版） | GPL-2.0 |
| [FFmpeg](https://ffmpeg.org) | 合并画面和声音、转格式 | 下载完需要合并时 | Windows / Linux：LGPL-2.1；macOS：GPL-3.0 |

这些程序都从各自的官方发布页原样下载，作为独立程序调用，版权归原作者。在「设置 → 内核」里可以看到版本、更新，或在「规则」里给某个网站指定内核顺序。

## 下载

国内建议从官网下载，速度快很多：**[www.xhti.com.cn/fetch](https://www.xhti.com.cn/fetch/)**。

也可以到 [Releases](../../releases) 下载：

| 系统 | 文件 | 自带内核 |
| --- | --- | --- |
| Windows | `-setup.exe` 安装包，或 `-portable.zip` 免安装版 | yt-dlp、lux、aria2、ffmpeg |
| macOS（M 芯片和 Intel 通用） | `-macos-universal.dmg` | yt-dlp、lux、aria2-next、ffmpeg |
| Linux（x64） | `-linux-x64.tar.gz`，解压后运行 `xhti_fetch` | yt-dlp、lux、aria2-next、ffmpeg |

- Windows 安装后桌面和开始菜单里都有「XHTI Fetch」。
- macOS 版没有付费签名，把程序拖进「应用程序」后，第一次打开会提示无法验证开发者：
  - macOS 15 及以上：先双击一次，点「完成」，再到「系统设置 → 隐私与安全性」，在页面下方点「仍要打开」。
  - macOS 14 及以下：右键点程序 →「打开」→ 再点「打开」。
  - 如果提示「已损坏」，在终端运行 `xattr -cr "/Applications/XHTI Fetch.app"`。
- Linux 版暂时没有内置浏览器（可以用浏览器插件同步登录）。
- 程序会自己检查新版本，有新版时「设置」图标上会出现小红点，在「设置 → 版本」里可以直接下载并安装。
- 每个版本的改动见 [用户协议](assets/agreement.md) · [CHANGELOG.md](CHANGELOG.md)。

## 浏览器插件

装上以后，在任何网页上点工具栏的 XHTI Fetch 图标：

- **下载此页**：把当前网页交给 XHTI Fetch（自动选内核、自动用已保存的账号）
- **同步登录**：把这个网站在浏览器里的登录状态存进 XHTI Fetch 的「账号」，不用再在内置浏览器里登录一遍
- **网页里的视频**：列出当前页面加载过的视频地址，点「下载」
- 右键菜单也能用：「用 XHTI Fetch 下载此页 / 链接 / 视频」

安装（Chrome、Edge 都一样）：

1. 到 [Releases](../../releases) 下载 `…-browser-extension.zip`，解压到一个以后不会删的文件夹
2. 浏览器打开 `chrome://extensions`（Edge 是 `edge://extensions`），打开右上角的「开发者模式」
3. 点「加载已解压的扩展程序」，选刚才解压的文件夹
4. 打开 XHTI Fetch，点插件图标里的「配对」，再把程序弹出的 6 位配对码输进插件

插件只和本机的 XHTI Fetch 通信（`127.0.0.1`），程序要开着才能用；没配对的插件或网页都发不了下载任务。

## 开发

```bash
flutter pub get
flutter run -d macos     # macOS 需要 CocoaPods
dart analyze lib
```

三个系统的安装包都由 GitHub Actions（`.github/workflows/build.yml`）打包：推送 `v*` 标签或手动运行。

## 说明

- 请只下载你有权保存的内容，仅供个人学习和参考，不要重新上传或用于商业用途。
- 本工具不会、也不能破解带 DRM 加密的内容（如会员正片）。
- 登录信息（Cookie）只保存在你自己的电脑上，不会上传到任何地方。
- 各下载内核的来源和许可见上面的「使用的内核」。

## 许可

XHTI Fetch 的代码用 [MIT 协议](LICENSE) 开源。

- 星晖科创 / XHTI 的名字、标志和图标不在 MIT 授权范围内，改版后发布请换成自己的名字和图标。
- 安装包里自带的下载内核各有自己的协议（见上面的「使用的内核」），协议原文在安装包 `engines/licenses` 文件夹里。

---

星晖科创 XHTI · [www.xhti.com.cn](https://www.xhti.com.cn)
