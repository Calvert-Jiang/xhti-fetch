# XHTI Fetch 待办

做完一项就把 `[ ]` 改成 `[x]`，写上日期。

## 下一步

- [ ] **浏览器插件**（Chrome / Edge）：在网页上点一下就把当前页面或视频发给 XHTI Fetch
  - 思路：程序开一个只在本机能访问的小接口（例如 `127.0.0.1` 上的端口，带随机口令），插件把网址发过去
  - 插件里也可以列出当前页面嗅探到的视频（插件能看到真实的网络请求，比内置浏览器更准）
  - 可选：注册 `xhti-fetch://` 链接，没装插件时也能从网页一键唤起
- [ ] 在真实的 Windows 电脑上完整测一遍：安装、内置浏览器登录 B站、嗅探、自带内核能不能直接用
- [ ] macOS 版也自带内核（打包时放进 `.app/Contents/Resources/engines/`），并做一个 `tool/build_macos.sh`

- [ ] 安装包瘦身：v0.1.1 有 95 MB，大头是 ffmpeg 的 avcodec（95 MB 未压缩）；已去掉 ffplay，可考虑只带精简编译的 ffmpeg

## 待验证

- [ ] N_m3u8DL-RE 的进度显示（还没用真实 m3u8 测过）
- [ ] gallery-dl 下图集（Intel Mac 没有官方包，要 `pip3 install -U gallery-dl`；Windows 自带安装）
- [ ] Windows 上内置浏览器的嗅探（用的是 WebView2 的请求拦截，和 Mac 不一样）
- [ ] 中文路径、带空格的保存目录

## 以后

- [ ] 下载完成后可选自动转码（例如统一转成 H.264 MP4，方便剪辑）
- [ ] 字幕 / 弹幕一起下载的开关
- [ ] 任务排序、拖拽调整优先级
- [ ] 去掉 `windows/CMakeLists.txt` 里的 `_SILENCE_EXPERIMENTAL_COROUTINE_DEPRECATION_WARNINGS`（等 flutter_inappwebview 修好旧写法）
- [ ] 背古诗文（像百词斩那样）——单独的新项目，XHTI Tools 系列

## 已完成

- [x] 2026-12-05 第一版：多内核自动切换、内置浏览器登录和嗅探、网站规则、一键装内核
- [x] 2026-12-05 暖白界面，去掉多余说明
- [x] 2026-12-05 国内网站默认 lux，B站仍先用 yt-dlp（不登录能拿 1080P）
- [x] 2026-12-05 Windows 安装包自带 yt-dlp、lux、aria2、ffmpeg
- [x] 2026-12-05 Intel Mac 不再装不兼容的 gallery-dl，装完先试运行
