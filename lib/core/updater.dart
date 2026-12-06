import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

/// 程序版本，和 pubspec.yaml 保持一致喵～
const appVersion = '0.2.5';

const _repo = 'Calvert-Jiang/xhti-fetch';

/// 检查 GitHub 上有没有新版本喵～
class Updater extends ChangeNotifier {
  String? latest; // 比如 0.2.1
  bool checking = false;
  String? error;

  bool get hasUpdate => latest != null && compareVersions(latest!, appVersion) > 0;

  /// Windows 版官网有，国内下载快；Mac、Linux 去 GitHub 发布页喵～
  String get downloadPage => Platform.isWindows ? 'https://www.xhti.com.cn/fetch/' : releasePage;
  String get releasePage => 'https://github.com/$_repo/releases/latest';

  Future<void> check() async {
    if (checking) return;
    checking = true;
    error = null;
    notifyListeners();
    try {
      latest = await _fetchLatest();
    } catch (e) {
      error = '检查更新失败，请稍后重试';
    } finally {
      checking = false;
      notifyListeners();
    }
  }

  Future<String> _fetchLatest() async {
    const ua = {'User-Agent': 'xhti-fetch'};
    try {
      final r = await http
          .get(Uri.parse('https://api.github.com/repos/$_repo/releases/latest'),
              headers: {...ua, 'Accept': 'application/vnd.github+json'})
          .timeout(const Duration(seconds: 15));
      if (r.statusCode == 200) {
        return _clean((jsonDecode(r.body) as Map)['tag_name'] as String);
      }
    } catch (_) {}
    // 接口被限流时，看 latest 跳转到哪个版本喵～
    final c = http.Client();
    try {
      final req = http.Request('GET', Uri.parse(releasePage))
        ..followRedirects = false
        ..headers.addAll(ua);
      final r = await c.send(req).timeout(const Duration(seconds: 15));
      final loc = r.headers['location'] ?? '';
      if (!loc.contains('/releases/tag/')) throw 'no tag';
      return _clean(Uri.decodeComponent(loc.split('/releases/tag/').last));
    } finally {
      c.close();
    }
  }

  static String _clean(String tag) => tag.trim().replaceFirst(RegExp(r'^v'), '');
}

/// 比较 0.2.10 和 0.2.9 这样的版本号：前者大返回正数喵～
int compareVersions(String a, String b) {
  List<int> parts(String v) =>
      v.split(RegExp(r'[.+-]')).map((s) => int.tryParse(s) ?? 0).toList();
  final x = parts(a), y = parts(b);
  for (var i = 0; i < 3; i++) {
    final d = (i < x.length ? x[i] : 0) - (i < y.length ? y[i] : 0);
    if (d != 0) return d;
  }
  return 0;
}
