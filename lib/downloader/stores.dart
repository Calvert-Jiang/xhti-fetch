import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../core/paths.dart';
import 'models.dart';

/// 登录账号。Cookie 只存在本机程序目录里，不会上传到任何地方。
class AccountStore extends ChangeNotifier {
  final List<SiteAccount> accounts = [];

  Future<void> load() async {
    final f = AppPaths.accountsFile;
    if (!f.existsSync()) return;
    try {
      final list = jsonDecode(await f.readAsString()) as List;
      accounts
        ..clear()
        ..addAll(list.map((e) => SiteAccount.fromJson(Map<String, dynamic>.from(e))));
    } catch (_) {}
  }

  Future<void> _save() async {
    notifyListeners();
    await writeJsonAtomic(AppPaths.accountsFile,
        jsonEncode(accounts.map((a) => a.toJson()).toList()));
  }

  SiteAccount? byId(String? id) {
    for (final a in accounts) {
      if (a.id == id) return a;
    }
    return null;
  }

  /// 按网址的域名自动找账号（同一网站有多个账号时用最近保存的）。
  SiteAccount? forUrl(String url) {
    final host = Uri.tryParse(url)?.host ?? '';
    if (host.isEmpty) return null;
    final list = accounts.where((a) => a.matchesHost(host)).toList()
      ..sort((a, b) => b.savedAt.compareTo(a.savedAt));
    return list.firstOrNull;
  }

  Future<void> upsert(SiteAccount a) async {
    final i = accounts.indexWhere((x) => x.id == a.id);
    if (i >= 0) {
      accounts[i] = a;
    } else {
      accounts.add(a);
    }
    await _save();
  }

  Future<void> remove(String id) async {
    accounts.removeWhere((a) => a.id == id);
    final f = File(cookieFilePath(id));
    if (f.existsSync()) f.deleteSync();
    await _save();
  }

  String cookieFilePath(String id) => p.join(AppPaths.accounts.path, '$id.cookies.txt');

  /// 写出 Netscape 格式的 cookies.txt 给 yt-dlp / gallery-dl / aria2 用。
  Future<String> writeCookieFile(SiteAccount a) async {
    final b = StringBuffer('# Netscape HTTP Cookie File\n# 由 XHTI Fetch 生成\n\n');
    for (final c in a.cookies) {
      var domain = c.domain.isEmpty ? a.domain : c.domain;
      final sub = domain.startsWith('.');
      if (c.httpOnly) domain = '#HttpOnly_$domain';
      b.writeln([
        domain,
        sub ? 'TRUE' : 'FALSE',
        c.path.isEmpty ? '/' : c.path,
        c.secure ? 'TRUE' : 'FALSE',
        '${c.expires ?? 0}',
        c.name,
        c.value,
      ].join('\t'));
    }
    final path = cookieFilePath(a.id);
    await File(path).writeAsString(b.toString());
    return path;
  }

  /// 「a=1; b=2」形式，给 lux / N_m3u8DL-RE 用。只取适用于这个网址的 Cookie。
  String cookieHeader(SiteAccount a, String url) {
    final host = Uri.tryParse(url)?.host.toLowerCase() ?? '';
    final items = a.cookies.where((c) {
      final d = c.domain.toLowerCase().replaceFirst(RegExp(r'^\.'), '');
      return d.isEmpty || host == d || host.endsWith('.$d');
    });
    return items.map((c) => '${c.name}=${c.value}').join('; ');
  }
}

class RuleStore extends ChangeNotifier {
  final List<SiteRule> rules = [];

  Future<void> load() async {
    final f = AppPaths.rulesFile;
    if (!f.existsSync()) {
      rules.addAll(_defaults());
      await save();
      return;
    }
    try {
      final list = jsonDecode(await f.readAsString()) as List;
      rules
        ..clear()
        ..addAll(list.map((e) => SiteRule.fromJson(Map<String, dynamic>.from(e))));
    } catch (_) {}
  }

  Future<void> save() async {
    notifyListeners();
    await writeJsonAtomic(AppPaths.rulesFile,
        const JsonEncoder.withIndent('  ').convert(rules.map((r) => r.toJson()).toList()));
  }

  SiteRule? match(String url) {
    for (final r in rules) {
      if (r.matches(url)) return r;
    }
    return null;
  }

  /// 第一次打开时给几条示例规则，用户可以随便改。
  List<SiteRule> _defaults() => [
        SiteRule(
          id: newId(),
          name: '抖音（lux 更稳）',
          pattern: '*douyin.com*',
          engines: ['lux', 'ytdlp'],
        ),
        SiteRule(
          id: newId(),
          name: '小红书图文',
          pattern: '*xiaohongshu.com*',
          engines: ['gallerydl', 'ytdlp'],
        ),
        SiteRule(
          id: newId(),
          name: '示例：已停用',
          pattern: '*example.com/course/*',
          engines: ['m3u8', 'ytdlp'],
          extraArgs: {'m3u8': '--thread-count 16'},
          enabled: false,
        ),
      ];
}
