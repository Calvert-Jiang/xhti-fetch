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

const fileNameOptions = {
  'title_id': '标题 [编号]',
  'title': '标题',
  'uploader_title': '作者 - 标题',
  'date_title': '日期 标题',
};
const containerOptions = {'mp4': 'MP4', 'mkv': 'MKV'};
const audioFormatOptions = {'m4a': 'M4A', 'mp3': 'MP3', 'opus': 'Opus', 'flac': 'FLAC'};
const audioCodecOptions = {'aac': 'AAC 优先', 'opus': 'Opus 优先', 'any': '不限'};
const subLangOptions = {'zh': '中文', 'zh_en': '中文和英文', 'all': '全部语言'};
const rateOptions = {'': '不限速', '1M': '1 MB/s', '2M': '2 MB/s', '5M': '5 MB/s', '10M': '10 MB/s', '20M': '20 MB/s'};
const threadOptions = {4: '4 线程', 8: '8 线程', 16: '16 线程', 32: '32 线程'};
const retryOptions = {3: '3 次', 10: '10 次', 30: '30 次'};

class AppSettings extends ChangeNotifier {
  String downloadDir = '';
  int concurrency = 2;
  String proxy = '';
  String defaultQuality = 'best';
  bool allowPlaylist = false;
  String codec = 'h264'; // h264 / h265 / av1 / any

  // 主界面「附加」菜单，选过会记住喵～
  bool wantSubs = false;
  bool wantDanmaku = false;
  bool wantCover = false;

  // 设置 → 常规 里的下载细节喵～
  String fileName = 'title_id';
  String container = 'mp4';
  String audioFormat = 'm4a';
  String audioCodec = 'aac';
  String subLangs = 'zh';
  bool embedSubs = true;
  bool embedCover = true;
  bool skipDownloaded = false;
  String rateLimit = '';
  int threads = 8;
  int retries = 10;
  int agreedVersion = 0; // 同意过的用户协议版本，0 = 还没同意过喵～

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
        T pick<T>(String k, Map<T, String> opts, T def) => opts.containsKey(m[k]) ? m[k] as T : def;
        wantSubs = m['wantSubs'] == true;
        wantDanmaku = m['wantDanmaku'] == true;
        wantCover = m['wantCover'] == true;
        fileName = pick('fileName', fileNameOptions, 'title_id');
        container = pick('container', containerOptions, 'mp4');
        audioFormat = pick('audioFormat', audioFormatOptions, 'm4a');
        audioCodec = pick('audioCodec', audioCodecOptions, 'aac');
        subLangs = pick('subLangs', subLangOptions, 'zh');
        embedSubs = m['embedSubs'] as bool? ?? true;
        embedCover = m['embedCover'] as bool? ?? true;
        skipDownloaded = m['skipDownloaded'] == true;
        rateLimit = pick('rateLimit', rateOptions, '');
        threads = pick('threads', threadOptions, 8);
        retries = pick('retries', retryOptions, 10);
        agreedVersion = (m['agreedVersion'] as num?)?.toInt() ?? 0;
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
        'wantSubs': wantSubs,
        'wantDanmaku': wantDanmaku,
        'wantCover': wantCover,
        'fileName': fileName,
        'container': container,
        'audioFormat': audioFormat,
        'audioCodec': audioCodec,
        'subLangs': subLangs,
        'embedSubs': embedSubs,
        'embedCover': embedCover,
        'skipDownloaded': skipDownloaded,
        'rateLimit': rateLimit,
        'threads': threads,
        'retries': retries,
        'agreedVersion': agreedVersion,
      }),
    );
  }
}
