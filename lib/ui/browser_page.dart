import 'dart:collection';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import '../app_state.dart';
import '../core/paths.dart';
import '../core/theme.dart';
import '../downloader/doc_capture.dart';
import '../downloader/models.dart';
import '../main.dart';
import 'common.dart';

/// Windows 上 WebView2 的数据（登录状态）放在程序数据目录，避免装在 Program Files 里写不进去。
WebViewEnvironment? webViewEnvironment;

Future<void> initWebViewEnvironment() async {
  if (!Platform.isWindows) return;
  try {
    final available = await WebViewEnvironment.getAvailableVersion();
    if (available == null) return; // 没装 WebView2 运行库
    webViewEnvironment = await WebViewEnvironment.create(
      settings: WebViewEnvironmentSettings(userDataFolder: '${AppPaths.root.path}\\webview'),
    );
  } catch (_) {}
}

class SniffedMedia {
  SniffedMedia(this.url, this.kind, this.pageUrl, this.pageTitle);
  final String url;
  final String kind; // m3u8 / mpd / 视频 / 音频 / 分段
  final String pageUrl;
  final String pageTitle;
  final DateTime time = DateTime.now();
  Map<String, String> requestHeaders = {};

  /// 画面和声音分开的视频（B站 .m4s）里的画面流，下载时配上最新的声音流喵～
  bool dashVideo = false;
  String label = '';
}

// B站分段流的编号：…-1-30080.m4s 里的 30080 → 1080P喵～
const _biliQuality = {
  16: '360P', 32: '480P', 64: '720P', 66: '720P', 74: '720P60', 77: '1080P', 80: '1080P',
  112: '1080P+', 116: '1080P60', 120: '4K', 125: 'HDR', 126: '杜比视界', 127: '8K',
};
const _biliAudio = {30216, 30232, 30280, 30250, 30251};

/// .m4s 是画面（返回清晰度）、声音（返回 'audio'），认不出来返回 null 喵～
String? dashRole(String url) {
  final m = RegExp(r'-(\d{5,6})\.m4s$').firstMatch(Uri.tryParse(url)?.path ?? '');
  final id = int.tryParse(m?.group(1) ?? '') ?? 0;
  if (_biliAudio.contains(id)) return 'audio';
  if (id >= 30000 && id < 31000) return _biliQuality[id % 1000] ?? '';
  if (id >= 100000 && id < 101000) return '';
  return null;
}

final _mediaRe = RegExp(r'\.(m3u8|mpd|mp4|flv|webm|mov|mkv|m4a|mp3|aac|m4s)(?:$|[?#])', caseSensitive: false);

String? classify(String url) {
  if (!url.startsWith('http')) return null;
  final lower = url.toLowerCase();
  final m = _mediaRe.firstMatch(Uri.tryParse(url)?.path ?? '');
  final ext = m?.group(1)?.toLowerCase() ??
      (lower.contains('.m3u8') ? 'm3u8' : null) ??
      (lower.contains('mime=video') || lower.contains('mime_type=video') ? 'mp4' : null);
  return switch (ext) {
    'm3u8' => 'm3u8',
    'mpd' => 'mpd',
    'm4s' => '分段',
    'm4a' || 'mp3' || 'aac' => '音频',
    null => null,
    _ => '视频',
  };
}

/// 注入网页的脚本：拦截 fetch / XHR，并定时扫描 <video> 和已加载资源，把媒体地址发回来。
const _sniffScript = r'''
(function () {
  if (window.__xhtiSniff) return; window.__xhtiSniff = true;
  var seen = {};
  function report(u) {
    try {
      if (!u || typeof u !== 'string') return;
      u = new URL(u, location.href).href;
      if (u.indexOf('http') !== 0 || seen[u]) return;
      if (!/\.(m3u8|mpd|mp4|flv|webm|mov|mkv|m4a|mp3|aac|m4s)([?#]|$)|mime=video|mime_type=video/i.test(u)) return;
      var h = window.flutter_inappwebview;
      if (!h || !h.callHandler) return; // 还没准备好，下次扫描再报
      seen[u] = 1;
      h.callHandler('xhtiSniff', u);
    } catch (e) {}
  }
  var of = window.fetch;
  if (of) window.fetch = function (i, o) { try { report(typeof i === 'string' ? i : i && i.url); } catch (e) {} return of.apply(this, arguments); };
  var oo = XMLHttpRequest.prototype.open;
  XMLHttpRequest.prototype.open = function (m, u) { try { report(String(u)); } catch (e) {} return oo.apply(this, arguments); };
  setInterval(function () {
    try {
      document.querySelectorAll('video,audio,source').forEach(function (v) { report(v.currentSrc || v.src); });
      performance.getEntriesByType('resource').forEach(function (r) { report(r.name); });
    } catch (e) {}
  }, 1500);
})();
''';

class BrowserPage extends StatefulWidget {
  const BrowserPage({super.key});

  /// 别的页面要存文档时把网址放这里：浏览器打开它，加载完自动存成 PDF 喵～
  static final openDocument = ValueNotifier<String?>(null);

  @override
  State<BrowserPage> createState() => _BrowserPageState();
}

class _BrowserPageState extends State<BrowserPage> with AutomaticKeepAliveClientMixin {
  InAppWebViewController? _web;
  final _address = TextEditingController();
  final List<SniffedMedia> _found = [];
  String? _dashAudio; // 最近一条声音流喵～
  final Set<String> _foundUrls = {};
  String _pageUrl = '';
  String _pageTitle = '';
  double _progress = 1;
  bool _showPanel = false; // 嗅探到东西时再自动展开，平时保持简洁喵～
  bool _started = false;

  static const _quick = {
    '哔哩哔哩': 'https://www.bilibili.com',
    '抖音': 'https://www.douyin.com',
    '微博': 'https://weibo.com',
    '小红书': 'https://www.xiaohongshu.com',
    'YouTube': 'https://www.youtube.com',
    'X': 'https://x.com',
  };

  DownloadTask? _capturing; // 正在存 PDF 的任务喵～
  bool _autoCapture = false;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    BrowserPage.openDocument.addListener(_onOpenDocument);
    App.queue.onCaptureRetry = (u) => BrowserPage.openDocument.value = u;
  }

  @override
  void dispose() {
    BrowserPage.openDocument.removeListener(_onOpenDocument);
    super.dispose();
  }

  void _onOpenDocument() {
    final u = BrowserPage.openDocument.value;
    if (u == null) return;
    BrowserPage.openDocument.value = null;
    Shell.index.value = 1;
    _go(u);
    _autoCapture = true;
    _autoSave();
  }

  /// 等文档页真正显示出来再自动保存；遇到验证码或登录页就先等着，用户通过后再存喵～
  /// 不靠「加载完成」事件：文档网站常常一直在加载东西，那个事件可能永远等不到喵～
  Future<void> _autoSave() async {
    final started = DateTime.now();
    while (_autoCapture && DateTime.now().difference(started) < const Duration(minutes: 3)) {
      await Future.delayed(const Duration(milliseconds: 1500));
      final c = _web;
      if (c == null || !_autoCapture) continue;
      bool found;
      try {
        found = await c.evaluateJavascript(source: hasDocPagesJs) == true;
      } catch (_) {
        found = false;
      }
      if (found) {
        _autoCapture = false;
        await Future.delayed(const Duration(milliseconds: 1500)); // 让阅读器把页面画完喵～
        await _saveAsPdf();
        return;
      }
    }
  }

  /// 把网页上看得到的内容存成 PDF，进度显示在下载列表里喵～
  Future<void> _saveAsPdf() async {
    final web = _web;
    if (web == null || _pageUrl.isEmpty || _capturing != null) return;
    final t = App.queue.addCapture(_pageUrl, title: _pageTitle.isEmpty ? null : _pageTitle);
    setState(() => _capturing = t);
    try {
      final res = await captureDocument(
        web,
        title: _pageTitle,
        outDir: t.outputDir,
        canceled: () => App.queue.wasCanceled(t),
        onProgress: (done, total) {
          t.progress = total == 0 ? -1 : done / total;
          t.speed = '$done / $total 页';
          App.queue.captureChanged(t);
          if (mounted) setState(() {});
        },
      );
      t
        ..status = TaskStatus.done
        ..progress = 1
        ..speed = ''
        ..outputFile = res.file.path
        ..attempts.add(res.partial ? '网页存 PDF：后面需要登录或付费，只存了 ${res.pages} 页' : '网页存 PDF：成功');
      if (mounted) {
        toast(
            context,
            res.partial
                ? '这部分需要登录或付费才能查看，只保存了能免费查看的 ${res.pages} 页'
                : '已保存为 PDF。只保存你能免费查看的部分，存下的文档仅供个人学习');
      }
    } catch (e) {
      final canceled = App.queue.wasCanceled(t);
      t
        ..status = canceled ? TaskStatus.canceled : TaskStatus.failed
        ..speed = ''
        ..error = canceled ? null : '$e'.replaceFirst('Exception: ', '')
        ..attempts.add('网页存 PDF：${canceled ? '已取消' : '失败'}');
    } finally {
      App.queue.captureChanged(t);
      if (mounted) setState(() => _capturing = null);
    }
  }

  void _go(String text) {
    var u = text.trim();
    if (u.isEmpty) return;
    if (!RegExp(r'^[a-z]+://', caseSensitive: false).hasMatch(u)) {
      u = u.contains('.') && !u.contains(' ')
          ? 'https://$u'
          : 'https://www.bing.com/search?q=${Uri.encodeQueryComponent(u)}';
    }
    _autoCapture = false; // 自己换了网址就不再自动保存喵～
    setState(() => _started = true);
    if (_web != null) {
      _web!.loadUrl(urlRequest: URLRequest(url: WebUri(u)));
    } else {
      _address.text = u; // 等 WebView 创建后加载
    }
  }

  void _onMedia(String url, {Map<String, String>? headers}) {
    var kind = classify(url);
    if (kind == null) return;
    // .m4s 是画面和声音拆开的分段流（B站等），单下一段没声音或没画面；
    // 改成列一条「整页」，下载时解析整个网页，自动合并音画喵～
    // 认得出来的（B站）按清晰度列出画面，下载时自动配上声音；认不出来就列「整页」交给程序解析喵～
    String? label;
    if (kind == '分段') {
      final role = dashRole(url);
      if (role == 'audio') {
        _dashAudio = url;
        return;
      }
      if (role != null) {
        kind = '视频';
        label = role;
      } else {
        if (_pageUrl.isEmpty) return;
        kind = '整页';
        url = _pageUrl;
      }
    }
    final key = kind == '整页'
        ? 'page:$url'
        : label != null
            ? url.split('?').first
            : url;
    if (_foundUrls.contains(key)) return;
    _foundUrls.add(key);
    final m = SniffedMedia(url, kind, _pageUrl, _pageTitle);
    if (label != null) {
      m.dashVideo = true;
      m.label = label;
    }
    if (headers != null) m.requestHeaders = headers;
    if (!mounted) return;
    setState(() {
      if (_found.isEmpty) _showPanel = true;
      _found.insert(0, m);
    });
  }

  Future<Map<String, String>> _headersFor(SniffedMedia m) async {
    final h = <String, String>{};
    if (m.pageUrl.isNotEmpty) h['Referer'] = m.pageUrl;
    try {
      final ua = await _web?.evaluateJavascript(source: 'navigator.userAgent');
      if (ua is String && ua.isNotEmpty) h['User-Agent'] = ua;
    } catch (_) {}
    for (final e in m.requestHeaders.entries) {
      final k = e.key.toLowerCase();
      if (k == 'referer' || k == 'origin' || k == 'user-agent') h[e.key] = e.value;
    }
    final cookies = await _cookiesFor(m.url);
    if (cookies.isNotEmpty) {
      h['Cookie'] = cookies.map((c) => '${c.name}=${c.value}').join('; ');
    }
    return h;
  }

  Future<List<Cookie>> _cookiesFor(String url) async {
    try {
      return await CookieManager.instance(webViewEnvironment: webViewEnvironment)
          .getCookies(url: WebUri(url), webViewController: _web);
    } catch (_) {
      return [];
    }
  }

  Future<void> _downloadMedia(SniffedMedia m) async {
    if (m.kind == '整页') {
      App.queue.add(m.url); // 自动选内核，和粘贴网址一样喵～
      if (mounted) toast(context, '已添加');
      return;
    }
    final headers = await _headersFor(m);
    if (m.dashVideo && _dashAudio != null) {
      App.queue.add(m.url,
          accountId: 'none',
          headers: headers,
          audioUrl: _dashAudio,
          title: [m.pageTitle.isEmpty ? 'video' : m.pageTitle, m.label].where((e) => e.isNotEmpty).join(' '));
      if (mounted) toast(context, '已添加');
      return;
    }
    final engine = switch (m.kind) {
      'm3u8' || 'mpd' => 'm3u8',
      _ => App.engines.isInstalled('aria2') ? 'aria2' : 'ytdlp',
    };
    App.queue.add(m.url,
        engine: engine,
        accountId: 'none', // Cookie 已经放在请求头里
        headers: headers,
        title: m.pageTitle.isEmpty ? null : m.pageTitle);
    if (mounted) toast(context, '已添加');
  }

  void _downloadPage() {
    if (_pageUrl.isEmpty) return;
    App.queue.add(_pageUrl);
    toast(context, '已添加');
    Shell.index.value = 0;
  }

  /// 把内置浏览器当前网站的登录状态保存成账号。
  Future<void> _saveLogin() async {
    if (_pageUrl.isEmpty) return;
    final host = Uri.parse(_pageUrl).host;
    final domain = baseDomain(host);
    final all = <String, Cookie>{};
    for (final u in {_pageUrl, 'https://$domain/', 'https://www.$domain/'}) {
      for (final c in await _cookiesFor(u)) {
        all['${c.domain}|${c.path}|${c.name}'] = c;
      }
    }
    if (!mounted) return;
    if (all.isEmpty) {
      toast(context, '该网站暂无登录信息，请先在网页中登录');
      return;
    }
    final existing = App.accounts.accounts.where((a) => a.domain == domain).toList();
    final nameCtl = TextEditingController(
        text: existing.isNotEmpty ? existing.first.name : '$domain 账号');
    final domainCtl = TextEditingController(text: domain);
    String target = existing.isNotEmpty ? existing.first.id : 'new';
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, setD) => AlertDialog(
          title: const Text('保存登录状态', style: TextStyle(fontSize: 17)),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('已读取 ${all.length} 条 Cookie。保存后，下载该网站的视频时将自动使用此登录状态。'
                    '登录信息仅保存在本机。',
                    style: const TextStyle(color: XColors.textMuted, fontSize: 13)),
                const SizedBox(height: 14),
                if (existing.isNotEmpty) ...[
                  Select<String>(
                    label: '保存到',
                    width: 420,
                    value: target,
                    items: {
                      for (final a in existing) a.id: '更新「${a.name}」',
                      'new': '新建一个账号',
                    },
                    onChanged: (v) => setD(() => target = v),
                  ),
                  const SizedBox(height: 12),
                ],
                TextField(controller: nameCtl, decoration: const InputDecoration(labelText: '账号名称')),
                const SizedBox(height: 12),
                TextField(controller: domainCtl, decoration: const InputDecoration(labelText: '适用网站域名')),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('取消')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('保存')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    final cookies = all.values
        .map((c) => StoredCookie(
              name: c.name,
              value: '${c.value}',
              domain: c.domain ?? domainCtl.text.trim(),
              path: c.path ?? '/',
              secure: c.isSecure ?? false,
              httpOnly: c.isHttpOnly ?? false,
              expires: c.expiresDate == null ? null : c.expiresDate! ~/ 1000,
            ))
        .toList();
    final acc = SiteAccount(
      id: target == 'new' ? newId() : target,
      name: nameCtl.text.trim().isEmpty ? domain : nameCtl.text.trim(),
      domain: domainCtl.text.trim().isEmpty ? domain : domainCtl.text.trim(),
      cookies: cookies,
    );
    await App.accounts.upsert(acc);
    if (mounted) toast(context, '已保存账号「${acc.name}」');
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return Column(
      children: [
        _toolbar(),
        if (_progress < 1) LinearProgressIndicator(value: _progress, minHeight: 2),
        Expanded(
          child: Row(
            children: [
              Expanded(
                child: !_started
                    ? _startPage()
                    // Windows 的网页画面是一帧帧截下来再贴进程序的，藏在后台也一直在截，很吃电脑；
                    // 所以离开浏览器页就关掉网页，回来再按原网址打开（登录状态还在）喵～
                    : Platform.isWindows
                        ? ValueListenableBuilder<int>(
                            valueListenable: Shell.index,
                            builder: (context, i, _) {
                              if (i == 1) return _webView();
                              _web = null;
                              return const SizedBox.shrink();
                            },
                          )
                        : _webView(),
              ),
              if (_showPanel) _sniffPanel(),
            ],
          ),
        ),
      ],
    );
  }

  Widget _toolbar() {
    Widget ib(IconData i, String tip, VoidCallback? f) => IconButton(
          tooltip: tip,
          onPressed: f,
          iconSize: 19,
          color: XColors.textMuted,
          icon: Icon(i),
        );
    return Container(
      padding: EdgeInsets.fromLTRB(12, titleBarInset + 8, 12, 8),
      decoration: const BoxDecoration(
        color: XColors.bg,
        border: Border(bottom: BorderSide(color: XColors.border)),
      ),
      child: Row(children: [
        ib(Icons.arrow_back_rounded, '后退', () => _web?.goBack()),
        ib(Icons.arrow_forward_rounded, '前进', () => _web?.goForward()),
        ib(Icons.refresh_rounded, '刷新', () => _web?.reload()),
        const SizedBox(width: 6),
        Expanded(
          child: TextField(
            controller: _address,
            style: const TextStyle(fontSize: 13),
            decoration: const InputDecoration(
              hintText: '输入网址或搜索',
              prefixIcon: Icon(Icons.public, size: 17),
            ),
            onSubmitted: _go,
          ),
        ),
        const SizedBox(width: 8),
        OutlinedButton.icon(
          onPressed: _pageUrl.isEmpty ? null : _saveLogin,
          icon: const Icon(Icons.key_rounded, size: 16),
          label: const Text('保存登录'),
        ),
        const SizedBox(width: 8),
        Tooltip(
          message: '只保存你能免费查看的部分，存下的文档仅供个人学习',
          child: OutlinedButton.icon(
            onPressed: _pageUrl.isEmpty || _capturing != null ? null : _saveAsPdf,
            icon: const Icon(Icons.picture_as_pdf_outlined, size: 16),
            label: Text(_capturing == null
                ? '保存为 PDF'
                : _capturing!.speed.isEmpty
                    ? '正在保存…'
                    : '正在保存 ${_capturing!.speed}'),
          ),
        ),
        const SizedBox(width: 8),
        FilledButton.icon(
          onPressed: _pageUrl.isEmpty ? null : _downloadPage,
          icon: const Icon(Icons.download_rounded, size: 17),
          label: const Text('下载此页'),
        ),
        const SizedBox(width: 4),
        IconButton(
          tooltip: _showPanel ? '收起嗅探面板' : '展开嗅探面板',
          onPressed: () => setState(() => _showPanel = !_showPanel),
          icon: Badge(
            isLabelVisible: _found.isNotEmpty,
            label: Text('${_found.length}'),
            backgroundColor: XColors.goldDark,
            textColor: XColors.navy,
            child: const Icon(Icons.radar_rounded, size: 20),
          ),
        ),
      ]),
    );
  }

  Widget _startPage() => Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.language_rounded, size: 36, color: XColors.goldDark),
              const SizedBox(height: 20),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: [
                  for (final e in _quick.entries)
                    ActionChip(
                      label: Text(e.key),
                      backgroundColor: XColors.panel,
                      side: const BorderSide(color: XColors.border),
                      onPressed: () {
                        _address.text = e.value;
                        _go(e.value);
                      },
                    ),
                ],
              ),
              if (Platform.isWindows && webViewEnvironment == null) ...[
                const SizedBox(height: 18),
                const Text('未检测到 Microsoft Edge WebView2 运行库，内置浏览器可能无法使用。',
                    style: TextStyle(color: XColors.red, fontSize: 12)),
              ],
            ],
          ),
        ),
      );

  Widget _webView() => InAppWebView(
        webViewEnvironment: webViewEnvironment,
        initialUrlRequest: URLRequest(url: WebUri(_address.text)),
        initialSettings: InAppWebViewSettings(
          javaScriptEnabled: true,
          useOnLoadResource: true,
          useShouldInterceptRequest: Platform.isWindows,
          mediaPlaybackRequiresUserGesture: false,
          isInspectable: false,
        ),
        initialUserScripts: UnmodifiableListView([
          UserScript(source: _sniffScript, injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START),
        ]),
        onWebViewCreated: (c) {
          _web = c;
          c.addJavaScriptHandler(
            handlerName: 'xhtiSniff',
            callback: (args) {
              if (args.isNotEmpty) _onMedia('${args.first}');
              return null;
            },
          );
        },
        onLoadStart: (c, url) {
          setState(() {
            _pageUrl = url?.toString() ?? '';
            _address.text = _pageUrl;
          });
        },
        onLoadStop: (c, url) async {
          final title = await c.getTitle();
          setState(() {
            _pageUrl = url?.toString() ?? _pageUrl;
            _pageTitle = title ?? '';
            _address.text = _pageUrl;
          });
        },
        onTitleChanged: (c, title) => setState(() => _pageTitle = title ?? ''),
        onUpdateVisitedHistory: (c, url, _) {
          // 单页应用（B站、抖音）切换视频不会重新加载页面
          setState(() {
            _pageUrl = url?.toString() ?? _pageUrl;
            _address.text = _pageUrl;
          });
        },
        onProgressChanged: (c, p) => setState(() => _progress = p / 100),
        onLoadResource: (c, r) {
          final u = r.url?.toString();
          if (u != null) _onMedia(u);
        },
        shouldInterceptRequest: Platform.isWindows
            ? (c, req) async {
                final u = req.url.toString();
                if (classify(u) != null) {
                  final h = <String, String>{};
                  req.headers?.forEach((k, v) => h[k] = v);
                  _onMedia(u, headers: h);
                }
                return null; // 不改动请求
              }
            : null,
        onCreateWindow: (c, action) async {
          // 网页要开新窗口（比如登录弹窗）时，直接在当前页打开
          final u = action.request.url;
          if (u != null) c.loadUrl(urlRequest: URLRequest(url: u));
          return false;
        },
      );

  Widget _sniffPanel() => Container(
        width: 330,
        decoration: const BoxDecoration(
          color: XColors.bgDeep,
          border: Border(left: BorderSide(color: XColors.border)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 8, 6),
              child: Row(children: [
                const Text('页面中的视频', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
                const Spacer(),
                TextButton(
                  onPressed: _found.isEmpty
                      ? null
                      : () => setState(() {
                            _found.clear();
                            _foundUrls.clear();
                            _dashAudio = null;
                          }),
                  child: const Text('清空', style: TextStyle(fontSize: 12)),
                ),
              ]),
            ),
            const Divider(height: 1),
            Expanded(
              child: _found.isEmpty
                  ? const Center(child: Text('暂无', style: TextStyle(color: XColors.dim, fontSize: 12)))
                  : ListView.separated(
                      padding: const EdgeInsets.all(10),
                      itemCount: _found.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 6),
                      itemBuilder: (context, i) {
                        final m = _found[i];
                        final color = switch (m.kind) {
                          'm3u8' || 'mpd' => XColors.gold,
                          '整页' => XColors.navy,
                          '视频' => XColors.green,
                          '音频' => XColors.blue,
                          _ => XColors.dim,
                        };
                        return Container(
                          padding: const EdgeInsets.fromLTRB(10, 8, 4, 8),
                          decoration: BoxDecoration(
                            color: XColors.panel,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: XColors.border),
                          ),
                          child: Row(children: [
                            StatusChip(m.kind, color),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Tooltip(
                                message: m.url,
                                waitDuration: const Duration(milliseconds: 500),
                                child: Text(
                                  (m.kind == '整页' || m.dashVideo) && m.pageTitle.isNotEmpty
                                      ? [m.label, m.pageTitle].where((e) => e.isNotEmpty).join('  ')
                                      : Uri.tryParse(m.url)?.pathSegments.lastOrNull ?? m.url,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 12),
                                ),
                              ),
                            ),
                            IconButton(
                              tooltip: '下载',
                              iconSize: 18,
                              color: XColors.gold,
                              onPressed: () => _downloadMedia(m),
                              icon: const Icon(Icons.download_rounded),
                            ),
                          ]),
                        );
                      },
                    ),
            ),
          ],
        ),
      );
}

/// 取主域名：www.bilibili.com → bilibili.com，news.sina.com.cn → sina.com.cn。
String baseDomain(String host) {
  final parts = host.split('.');
  if (parts.length <= 2) return host;
  const second = {'com', 'net', 'org', 'gov', 'edu', 'co', 'ac'};
  final n = parts.length;
  if (parts[n - 1].length == 2 && second.contains(parts[n - 2]) && n >= 3) {
    return parts.sublist(n - 3).join('.');
  }
  return parts.sublist(n - 2).join('.');
}
