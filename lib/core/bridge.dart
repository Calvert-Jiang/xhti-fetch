import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'dart:math';

import '../downloader/engine_manager.dart';
import '../downloader/models.dart';
import '../downloader/queue.dart';
import '../downloader/stores.dart';
import 'paths.dart';
import 'updater.dart';

/// 配对过的浏览器插件喵～
class PairedClient {
  PairedClient({required this.token, required this.browser, this.origin, DateTime? pairedAt, this.lastSeen})
      : pairedAt = pairedAt ?? DateTime.now();

  final String token;
  final String browser; // Chrome / Edge
  final String? origin; // chrome-extension://<插件 id>
  final DateTime pairedAt;
  DateTime? lastSeen;

  Map<String, dynamic> toJson() => {
        'token': token,
        'browser': browser,
        'origin': origin,
        'pairedAt': pairedAt.toIso8601String(),
        'lastSeen': lastSeen?.toIso8601String(),
      };

  factory PairedClient.fromJson(Map<String, dynamic> m) => PairedClient(
        token: m['token'],
        browser: m['browser'] ?? '浏览器',
        origin: m['origin'],
        pairedAt: DateTime.tryParse(m['pairedAt'] ?? ''),
        lastSeen: DateTime.tryParse(m['lastSeen'] ?? ''),
      );
}

/// 一次配对：程序显示配对码，用户在插件里输入喵～
class PairRequest {
  PairRequest({required this.id, required this.code, required this.browser, this.origin});

  final String id;
  final String code; // 6 位数字
  final String browser;
  final String? origin;
  final DateTime created = DateTime.now();
  int attempts = 0;

  bool get expired => DateTime.now().difference(created) > const Duration(minutes: 3);
}

/// 给浏览器插件用的本机小接口喵～
///
/// 三道关喵～
/// 1. 只监听 127.0.0.1，别的电脑连不上喵～
/// 2. 普通网页带着自己的 Origin，或者想加自定义头时浏览器会先发 OPTIONS 来问，都会被拒绝喵～
/// 3. 下载、存账号必须带配对时发的密钥：插件点「配对」后，要输入程序里显示的配对码才拿得到喵～
class Bridge extends ChangeNotifier {
  Bridge(this.queue, this.accounts);

  final DownloadQueue queue;
  final AccountStore accounts;

  /// 插件按顺序试这几个端口喵～
  static const ports = [47811, 47812, 47813];

  HttpServer? _server;
  int? get port => _server?.port;
  bool get running => _server != null;

  /// 插件发来任务时通知界面（切到下载页、弹提示）喵～
  final StreamController<String> events = StreamController.broadcast();

  final List<PairedClient> clients = [];

  /// 正在等待输入的配对码；界面看到它不为空就弹窗显示配对码喵～
  final pairing = ValueNotifier<PairRequest?>(null);

  void cancelPair() => pairing.value = null;

  File get _file => File('${AppPaths.root.path}${Platform.pathSeparator}paired.json');

  Future<void> _load() async {
    if (!_file.existsSync()) return;
    try {
      final list = jsonDecode(await _file.readAsString()) as List;
      clients
        ..clear()
        ..addAll(list.map((e) => PairedClient.fromJson(Map<String, dynamic>.from(e))));
    } catch (_) {}
  }

  Future<void> _save() async {
    notifyListeners();
    await writeJsonAtomic(_file, jsonEncode(clients.map((c) => c.toJson()).toList()));
  }

  Future<void> unpair(PairedClient c) async {
    clients.remove(c);
    await _save();
  }

  PairedClient? _client(HttpRequest req) {
    final t = req.headers.value('x-xhti-token');
    if (t == null || t.length < 20) return null;
    for (final c in clients) {
      if (c.token == t) return c;
    }
    return null;
  }

  Future<void> start() async {
    await _load();
    for (final p in ports) {
      try {
        _server = await HttpServer.bind(InternetAddress.loopbackIPv4, p);
        break;
      } catch (_) {}
    }
    notifyListeners();
    _server?.listen(_handle, onError: (_) {});
  }

  static bool _fromExtension(String? origin) =>
      origin != null &&
      (origin.startsWith('chrome-extension://') ||
          origin.startsWith('moz-extension://') ||
          origin.startsWith('extension://'));

  Future<void> _handle(HttpRequest req) async {
    final res = req.response;
    final origin = req.headers.value('origin');
    try {
      // 带了来源就必须是插件；插件的 GET 请求浏览器可能不带来源喵～
      if (origin != null && !_fromExtension(origin)) {
        res.statusCode = HttpStatus.forbidden;
        return;
      }
      if (origin != null) {
        res.headers
          ..set('Access-Control-Allow-Origin', origin)
          ..set('Access-Control-Allow-Methods', 'GET, POST, OPTIONS')
          ..set('Access-Control-Allow-Headers', 'Content-Type, X-XHTI-Fetch, X-XHTI-Token');
      }
      res.headers.contentType = ContentType.json;
      if (req.method == 'OPTIONS') return;
      // 每个请求都要带这个自定义头：网页想带它，浏览器会先发 OPTIONS 来问，上面已经拒绝了喵～
      if (req.headers.value('x-xhti-fetch') != '1') {
        res.statusCode = HttpStatus.forbidden;
        return;
      }

      final path = req.uri.path;
      final client = _client(req);
      if (req.method == 'GET' && path == '/ping') {
        res.write(jsonEncode({'app': 'XHTI Fetch', 'version': appVersion, 'paired': client != null}));
        return;
      }
      if (req.method != 'POST') {
        res.statusCode = HttpStatus.notFound;
        return;
      }
      final text = await utf8.decodeStream(req).timeout(const Duration(seconds: 10));
      if (text.length > 2 * 1024 * 1024) throw const FormatException('请求内容过大');
      final body = jsonDecode(text) as Map<String, dynamic>;

      if (path == '/pair') {
        res.write(jsonEncode(_pair(body, origin)));
        return;
      }
      if (path == '/pair/confirm') {
        res.write(jsonEncode(await _confirm(body)));
        return;
      }
      // 下面的都要配对过喵～
      if (client == null) {
        res.statusCode = HttpStatus.unauthorized;
        res.write(jsonEncode({'ok': false, 'error': '尚未配对', 'paired': false}));
        return;
      }
      client.lastSeen = DateTime.now();

      switch (path) {
        case '/add':
          res.write(jsonEncode(_add(body)));
        case '/account':
          res.write(jsonEncode(await _account(body)));
        default:
          res.statusCode = HttpStatus.notFound;
      }
    } on FormatException catch (e) {
      res.statusCode = HttpStatus.badRequest;
      res.write(jsonEncode({'ok': false, 'error': e.message}));
    } catch (e) {
      res.statusCode = HttpStatus.badRequest;
      res.write(jsonEncode({'ok': false, 'error': '请求格式错误'}));
    } finally {
      await res.close();
    }
  }

  /// 第一步 {browser}：程序弹窗显示 6 位配对码，返回这次配对的编号喵～
  Map<String, dynamic> _pair(Map<String, dynamic> b, String? origin) {
    final browser = '${b['browser'] ?? '浏览器'}'.replaceAll(RegExp(r'[^\w\s\u4e00-\u9fff]'), '');
    final rnd = Random.secure();
    final req = PairRequest(
      id: base64Url.encode(List.generate(12, (_) => rnd.nextInt(256))),
      code: List.generate(6, (_) => rnd.nextInt(10)).join(),
      browser: browser.isEmpty ? '浏览器' : browser,
      origin: origin,
    );
    pairing.value = req; // 新的请求顶掉旧的喵～
    Future.delayed(const Duration(minutes: 3), () {
      if (pairing.value == req) pairing.value = null; // 过期了自动关掉弹窗喵～
    });
    return {'ok': true, 'id': req.id};
  }

  /// 第二步 {id, code}：插件里输入的配对码对了，就发一把随机密钥喵～
  Future<Map<String, dynamic>> _confirm(Map<String, dynamic> b) async {
    final req = pairing.value;
    if (req == null || req.id != b['id'] || req.expired) {
      throw const FormatException('配对已失效，请重新配对');
    }
    final code = '${b['code'] ?? ''}'.replaceAll(RegExp(r'\D'), '');
    if (code != req.code) {
      // 最多猜 5 次，防止被一个个试出来喵～
      if (++req.attempts >= 5) {
        pairing.value = null;
        throw const FormatException('错误次数过多，请重新配对');
      }
      throw const FormatException('配对码错误');
    }
    pairing.value = null;
    final rnd = Random.secure();
    final token = base64Url.encode(List.generate(32, (_) => rnd.nextInt(256))).replaceAll('=', '');
    clients.add(PairedClient(token: token, browser: req.browser, origin: req.origin));
    await _save();
    events.add('${req.browser} 已配对');
    return {'ok': true, 'token': token};
  }

  /// {url, title?, engine?, headers?}喵～
  Map<String, dynamic> _add(Map<String, dynamic> b) {
    final url = (b['url'] as String? ?? '').trim();
    final uri = Uri.tryParse(url);
    if (uri == null || !(uri.scheme == 'http' || uri.scheme == 'https')) {
      throw const FormatException('仅支持 http / https 链接');
    }
    final engine = b['engine'] as String?;
    final headers = <String, String>{};
    final h = b['headers'];
    if (h is Map) {
      for (final e in h.entries) {
        final k = '${e.key}';
        if (const {'referer', 'user-agent', 'cookie', 'origin'}.contains(k.toLowerCase())) {
          headers[k] = '${e.value}';
        }
      }
    }
    final title = (b['title'] as String?)?.trim();
    // 画面和声音分开的视频，插件会把声音地址一起发来喵～
    final audio = (b['audioUrl'] as String?)?.trim();
    final audioUri = audio == null ? null : Uri.tryParse(audio);
    final audioOk = audioUri != null && (audioUri.scheme == 'http' || audioUri.scheme == 'https');
    queue.add(
      url,
      engine: engine != null && engineById(engine) != null ? engine : null,
      accountId: headers.keys.any((k) => k.toLowerCase() == 'cookie') ? 'none' : null,
      headers: headers,
      audioUrl: audioOk ? audio : null,
      title: title == null || title.isEmpty || (engine == null && !audioOk) ? null : title,
    );
    events.add('已添加');
    return {'ok': true};
  }

  /// 把浏览器里的登录状态存成账号：{domain, cookies:[{name,value,domain,path,secure,httpOnly,expirationDate}]}喵～
  Future<Map<String, dynamic>> _account(Map<String, dynamic> b) async {
    final domain = (b['domain'] as String? ?? '').trim().replaceFirst(RegExp(r'^\.'), '');
    if (domain.isEmpty || !domain.contains('.')) throw const FormatException('域名无效');
    final list = (b['cookies'] as List? ?? const []).whereType<Map>().map((c) {
      final exp = c['expirationDate'];
      return StoredCookie(
        name: '${c['name']}',
        value: '${c['value']}',
        domain: '${c['domain'] ?? domain}',
        path: '${c['path'] ?? '/'}',
        secure: c['secure'] == true,
        httpOnly: c['httpOnly'] == true,
        expires: exp is num ? exp.toInt() : null,
      );
    }).toList();
    if (list.isEmpty) throw const FormatException('缺少登录信息');

    // 同一个网站已有账号就更新它，没有就新建喵～
    final existing = accounts.accounts.where((a) => a.domain == domain).toList()
      ..sort((x, y) => y.savedAt.compareTo(x.savedAt));
    final acc = existing.isNotEmpty
        ? (existing.first
          ..cookies = list
          ..savedAt = DateTime.now())
        : SiteAccount(id: newId(), name: domain, domain: domain, cookies: list);
    await accounts.upsert(acc);
    events.add('已保存 $domain 的登录信息');
    return {'ok': true, 'name': acc.name, 'count': list.length};
  }
}
