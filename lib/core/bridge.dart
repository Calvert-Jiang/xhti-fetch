import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../downloader/engine_manager.dart';
import '../downloader/models.dart';
import '../downloader/queue.dart';
import '../downloader/stores.dart';

/// 给浏览器插件用的本机小接口喵～
///
/// 只监听 127.0.0.1（别的电脑连不上），并且只接受浏览器插件发来的请求：
/// 普通网页发请求时浏览器会带上网页自己的 Origin，伪造不了，所以网页没法偷偷让程序下载东西喵～
class Bridge extends ChangeNotifier {
  Bridge(this.queue, this.accounts);

  final DownloadQueue queue;
  final AccountStore accounts;

  /// 插件按顺序试这几个端口喵～
  static const ports = [47811, 47812, 47813];
  static const version = '0.1.2';

  HttpServer? _server;
  int? get port => _server?.port;
  bool get running => _server != null;

  /// 插件发来任务时通知界面（切到下载页、弹提示）喵～
  final StreamController<String> events = StreamController.broadcast();

  Future<void> start() async {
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
      if (!_fromExtension(origin)) {
        res.statusCode = HttpStatus.forbidden;
        return;
      }
      res.headers
        ..set('Access-Control-Allow-Origin', origin!)
        ..set('Access-Control-Allow-Methods', 'GET, POST, OPTIONS')
        ..set('Access-Control-Allow-Headers', 'Content-Type')
        ..contentType = ContentType.json;
      if (req.method == 'OPTIONS') return;

      final path = req.uri.path;
      if (req.method == 'GET' && path == '/ping') {
        res.write(jsonEncode({'app': 'XHTI Fetch', 'version': version}));
        return;
      }
      if (req.method != 'POST') {
        res.statusCode = HttpStatus.notFound;
        return;
      }
      final text = await utf8.decodeStream(req).timeout(const Duration(seconds: 10));
      if (text.length > 2 * 1024 * 1024) throw const FormatException('太大了');
      final body = jsonDecode(text) as Map<String, dynamic>;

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
      res.write(jsonEncode({'ok': false, 'error': '请求格式不对'}));
    } finally {
      await res.close();
    }
  }

  /// {url, title?, engine?, headers?}喵～
  Map<String, dynamic> _add(Map<String, dynamic> b) {
    final url = (b['url'] as String? ?? '').trim();
    final uri = Uri.tryParse(url);
    if (uri == null || !(uri.scheme == 'http' || uri.scheme == 'https')) {
      throw const FormatException('只支持 http / https 链接');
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
    queue.add(
      url,
      engine: engine != null && engineById(engine) != null ? engine : null,
      accountId: headers.keys.any((k) => k.toLowerCase() == 'cookie') ? 'none' : null,
      headers: headers,
      title: title == null || title.isEmpty || engine == null ? null : title,
    );
    events.add('已添加');
    return {'ok': true};
  }

  /// 把浏览器里的登录状态存成账号：{domain, cookies:[{name,value,domain,path,secure,httpOnly,expirationDate}]}喵～
  Future<Map<String, dynamic>> _account(Map<String, dynamic> b) async {
    final domain = (b['domain'] as String? ?? '').trim().replaceFirst(RegExp(r'^\.'), '');
    if (domain.isEmpty || !domain.contains('.')) throw const FormatException('域名不对');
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
    if (list.isEmpty) throw const FormatException('没有登录信息');

    // 同一个网站已有账号就更新它，没有就新建喵～
    final existing = accounts.accounts.where((a) => a.domain == domain).toList()
      ..sort((x, y) => y.savedAt.compareTo(x.savedAt));
    final acc = existing.isNotEmpty
        ? (existing.first
          ..cookies = list
          ..savedAt = DateTime.now())
        : SiteAccount(id: newId(), name: domain, domain: domain, cookies: list);
    await accounts.upsert(acc);
    events.add('已保存 $domain 的登录');
    return {'ok': true, 'name': acc.name, 'count': list.length};
  }
}
