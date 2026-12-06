XHTI Fetch 自带的下载内核
========================

这些程序是独立的开源软件，从各自的官方发布页原样下载，由 XHTI Fetch 作为独立程序调用。
版权和许可归原作者，源代码请到下面的官方地址获取。
各协议的原文在旁边的 licenses 文件夹里；XHTI Fetch 本身用 MIT 协议（licenses/XHTI-Fetch-MIT.txt）。

yt-dlp       Unlicense      https://github.com/yt-dlp/yt-dlp
lux          MIT            https://github.com/iawia002/lux
aria2        GPL-2.0        Windows：https://github.com/aria2/aria2
                            macOS / Linux：aria2-next https://github.com/AnInsomniacy/aria2-next（命令行和 aria2 一样，文件名 aria2c）
FFmpeg       https://ffmpeg.org
             Windows / Linux：LGPL-2.1，构建来自 https://github.com/BtbN/FFmpeg-Builds
             macOS：GPL-3.0，构建来自 https://github.com/eugeneware/ffmpeg-static

在 XHTI Fetch「设置 → 内核」里点「更新」，新版会装到用户数据目录并优先使用。

源代码
------
这些内核的代码都没有被修改过（Mac 版只是把 M 芯片和 Intel 两个版本合并成一个文件并重新签名），对应版本的源代码可以在上面各项目的发布页（Releases）找到；
FFmpeg 的源代码也可以在 https://ffmpeg.org/download.html 下载。
如果找不到某个版本的源代码，可以在 https://github.com/Calvert-Jiang/xhti-fetch/issues 提出，我们会提供。
