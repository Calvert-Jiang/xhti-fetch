import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'paths.dart';

/// 功能开关：以后如果要做付费版，在这里区分哪些是 Pro 功能。
/// 现在是免费自用版，全部打开。
class Features {
  static const bool multiEngine = true;
  static const bool browserLogin = true;
  static const bool sniffing = true;
  static const bool customRules = true;
}

/// 视频编码：同样清晰度下优先哪一种喵～
const codecOptions = {
  'h264': 'H.264',
  'h265': 'H.265',
  'av1': 'AV1',
  'any': '编码不限',
};

class AppSettings extends ChangeNotifier {
  String downloadDir = '';
  int concurrency = 2;
  String proxy = '';
  String defaultQuality = 'best';
  bool allowPlaylist = false;
  String codec = 'h264'; // h264 / h265 / av1 / any

  Future<void> load() async {
    downloadDir = await AppPaths.defaultDownloadDir();
    final f = AppPaths.settingsFile;
    if (f.existsSync()) {
      try {
        final m = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
        downloadDir = (m['downloadDir'] as String?)?.trim().isNotEmpty == true
            ? m['downloadDir']
            : downloadDir;
        concurrency = (m['concurrency'] as int?)?.clamp(1, 6) ?? 2;
        proxy = m['proxy'] as String? ?? '';
        defaultQuality = m['defaultQuality'] as String? ?? 'best';
        allowPlaylist = m['allowPlaylist'] as bool? ?? false;
        codec = codecOptions.containsKey(m['codec']) ? m['codec'] : 'h264';
      } catch (_) {}
    }
  }

  Future<void> save() async {
    notifyListeners();
    await writeJsonAtomic(
      AppPaths.settingsFile,
      const JsonEncoder.withIndent('  ').convert({
        'downloadDir': downloadDir,
        'concurrency': concurrency,
        'proxy': proxy,
        'defaultQuality': defaultQuality,
        'allowPlaylist': allowPlaylist,
        'codec': codec,
      }),
    );
  }
}
