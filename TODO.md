# XHTI Fetch 待办

做完一项就把 `[ ]` 改成 `[x]`，写上日期。

## 下一步

- [ ] 在真实的 Chrome / Edge 里测一遍：下载此页、同步登录、网页里的视频、右键菜单（配对已测通）
- [ ] 浏览器插件上架 Edge 加载项商店（免费）/ Chrome 应用商店（要付一次 5 美元开发者注册费），以后不用开「开发者模式」
- [ ] 浏览器插件支持 Firefox
- [ ] Safari 扩展：用 Xcode 的 safari-web-extension-converter 把现有插件转成扩展，放进 Mac 版 XHTI Fetch.app 里一起装。没有 Apple 开发者账号时每次启动 Safari 都要在「开发」菜单里打开「允许未签名的扩展」；正式发布要开发者账号（99 美元/年）。Safari 的 webRequest 拿不到响应头，嗅探只能靠网址判断
- [ ] 可选：注册 `xhti-fetch://` 链接，没装插件时也能从网页一键唤起
- [ ] 在真实的 Windows 电脑上完整测一遍：安装、内置浏览器登录 B站、嗅探、自带内核能不能直接用

- [ ] 安装包瘦身：v0.1.1 有 95 MB，大头是 ffmpeg 的 avcodec（95 MB 未压缩）；已去掉 ffplay，可考虑只带精简编译的 ffmpeg

- [ ] 用户反馈 Windows 版很卡：v0.2.0 已做了几处可能原因的修正（见已完成），要在真实 Windows 上确认还卡不卡；还卡的话看任务管理器里是哪个进程占用
- [ ] Linux 版的内置浏览器（flutter_inappwebview 还不支持 Linux）
- [ ] aria2-next 很新（2026 年的项目），Mac / Linux 上多用一段时间看稳不稳；不稳就换回自己编译的 aria2（`./configure --with-appletls` 已验证能配置）
- [ ] Linux 出 AppImage / deb，macOS 正式签名公证（要 Apple 开发者账号，99 美元/年）

## 待验证

- [ ] macOS dmg、Linux 压缩包第一次由 GitHub Actions 打包，下载下来实际跑一遍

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

- [x] 2026-12-06 v0.2.1：插件和内置浏览器按清晰度列出 B站这类「画面声音分开」的视频，下载时把两条地址一起交给程序，下完自动合并（不用重新打开网页，刷新后也不怕）；认不出来的分段流列成「整页」
- [x] 2026-12-06 v0.2.1：Mac、Linux 安装包也带 aria2（用 aria2-next，已测过 yt-dlp 借它下 B站）；插件标题改用无衬线字体

- [x] 2026-12-05 v0.2.0：插件和程序要配对（程序显示 6 位配对码，在插件里输入）；旧版程序会提示更新
- [x] 2026-12-05 v0.2.0：检查更新（设置里显示版本，有新版时设置图标亮小红点）
- [x] 2026-12-05 v0.2.0：防卡顿——内核版本检测改成一个个来并缓存（不再每次打开都跑一遍 yt-dlp 等）；Windows 离开浏览器页就关掉网页（WebView2 在后台也一直截图）；关窗口时结束所有下载进程
- [x] 2026-12-05 v0.2.0：Windows 安装包默认创建桌面快捷方式；新增 macOS（通用版 dmg）和 Linux 打包

- [x] 2026-12-05 第一版：多内核自动切换、内置浏览器登录和嗅探、网站规则、一键装内核
- [x] 2026-12-05 暖白界面，去掉多余说明
- [x] 2026-12-05 国内网站默认 lux，B站仍先用 yt-dlp（不登录能拿 1080P）
- [x] 2026-12-05 Windows 安装包自带 yt-dlp、lux、aria2、ffmpeg
- [x] 2026-12-05 Intel Mac 不再装不兼容的 gallery-dl，装完先试运行
- [x] 2026-12-05 浏览器插件第一版（Chrome / Edge）：下载此页、同步登录、列出网页里的视频、右键菜单；程序在 127.0.0.1:47811 开本机接口，只接受插件的请求
