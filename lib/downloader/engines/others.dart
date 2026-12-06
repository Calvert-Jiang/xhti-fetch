import 'package:path/path.dart' as p;

import '../models.dart';
import 'engine.dart';

String? _ext(String url) {
  final path = Uri.tryParse(url)?.path ?? '';
  final e = p.extension(path).toLowerCase();
  return e.length > 1 && e.length <= 6 ? e : null;
}

// ─────────────────────────── lux ───────────────────────────

class LuxEngine extends Engine {
  @override
  String get id => 'lux';
  @override
  String get name => 'lux';
  @override
  String get description => '国内网站（B站、抖音、优酷等）的备用内核';
  @override
  String get binaryName => 'lux';
  @override
  List<String> get versionArgs => const ['-v'];
  @override
  String get homepage => 'https://github.com/iawia002/lux';
  @override
  ReleaseSource get release => ReleaseSource(
        repo: 'iawia002/lux',
        windowsAsset: RegExp(r'_Windows_x86_64\.zip$'),
        macX64Asset: RegExp(r'_Darwin_x86_64\.tar\.gz$'),
        macArmAsset: RegExp(r'_Darwin_arm64\.tar\.gz$'),
      );

  @override
  List<String> buildArgs(DownloadTask task, EngineContext ctx) {
    // lux 自带多线程（-m），比交给 aria2 RPC 好：能看到进度，B站音视频也会自动合并喵～
    final prefs = ctx.prefs;
    final args = <String>['-o', ctx.outputDir, '-m', '-n', '${prefs.threads}', '--retry', '${prefs.retries}'];
    if (task.subs || task.danmaku) args.add('-C');
    if (task.quality == 'audio') args.add('--audio-only');
    if (ctx.cookieHeader != null) args.addAll(['-c', ctx.cookieHeader!]);
    final referer = headerValue(task.headers, 'referer');
    if (referer.isNotEmpty) args.addAll(['-r', referer]);
    final ua = headerValue(task.headers, 'user-agent');
    if (ua.isNotEmpty) args.addAll(['-u', ua]);
    if (ctx.allowPlaylist) {
      args.add('-p');
      // lux 的集数写法和 yt-dlp 一样：1-10、3,5,8 喵～
      if (task.playlistItems.isNotEmpty) args.addAll(['--items', task.playlistItems]);
    }
    args.addAll(ctx.extraArgs);
    args.add(task.url);
    return args;
  }

  static final _title = RegExp(r'^\s*Title:\s+(.+)$');
  static final _speed = RegExp(r'(\d+(?:\.\d+)?\s?[KMGT]i?B(?:/s| p/s))');

  @override
  void parseLine(String line, ProgressInfo out) {
    final t = _title.firstMatch(line);
    if (t != null) {
      out.title = t.group(1)!.trim();
      return;
    }
    if (line.contains('Merging video parts')) out.merging = true;
    final pc = findPercent(line);
    if (pc != null) out.progress = pc;
    final sp = _speed.allMatches(line).lastOrNull;
    if (sp != null) out.speed = sp.group(1)!.replaceAll(' p/s', '/s');
  }

  @override
  bool looksFailed(List<String> log) =>
      log.any((l) => l.toLowerCase().startsWith('download error') ||
          l.contains('error:'));
}

// ─────────────────────────── gallery-dl ───────────────────────────

class GalleryDlEngine extends Engine {
  @override
  String get id => 'gallerydl';
  @override
  String get name => 'gallery-dl';
  @override
  String get description => '图片和图集（微博、小红书、Pixiv、X 等）';
  @override
  String get binaryName => 'gallery-dl';
  @override
  List<String> get altNames => const ['gallery-dl_macos'];
  @override
  String get homepage => 'https://github.com/mikf/gallery-dl';
  @override
  ReleaseSource get release => ReleaseSource(
        repo: 'gdl-org/builds',
        windowsAsset: RegExp(r'^gallery-dl_windows\.exe$'),
        // 官方 macOS 版只有 M 芯片（arm64）的，Intel Mac 用 pip 安装喵～
        macArmAsset: RegExp(r'^gallery-dl_macos$'),
      );

  @override
  List<String> buildArgs(DownloadTask task, EngineContext ctx) {
    final args = <String>['-d', ctx.outputDir, '-R', '${ctx.prefs.retries}'];
    if (ctx.prefs.rateLimit.isNotEmpty) args.addAll(['-r', ctx.prefs.rateLimit]);
    if (ctx.cookieFile != null) args.addAll(['--cookies', ctx.cookieFile!]);
    if (ctx.proxy != null && ctx.proxy!.isNotEmpty) {
      args.addAll(['--proxy', ctx.proxy!]);
    }
    final ua = headerValue(task.headers, 'user-agent');
    if (ua.isNotEmpty) args.addAll(['--user-agent', ua]);
    args.addAll(ctx.extraArgs);
    args.addAll(['--', task.url]);
    return args;
  }

  @override
  void parseLine(String line, ProgressInfo out) {
    // gallery-dl 每下载完一个文件就打印它的路径（已存在的前面带 #）。
    final l = line.trim();
    final isPath = l.startsWith('/') ||
        RegExp(r'^[A-Za-z]:\\').hasMatch(l) ||
        l.startsWith('# ');
    if (isPath) {
      out.outputFile = l.replaceFirst(RegExp(r'^#\s*'), '');
      out.fileDone = true;
    }
  }

  @override
  bool looksFailed(List<String> log) => !log.any((l) {
        final t = l.trim();
        return t.startsWith('/') ||
            RegExp(r'^[A-Za-z]:\\').hasMatch(t) ||
            t.startsWith('# ');
      });
}

// ─────────────────────────── N_m3u8DL-RE ───────────────────────────

class M3u8Engine extends Engine {
  @override
  String get id => 'm3u8';
  @override
  String get name => 'N_m3u8DL-RE';
  @override
  String get description => 'm3u8 / mpd 分段视频，常见于网课和小型网站';
  @override
  String get binaryName => 'N_m3u8DL-RE';
  @override
  String get homepage => 'https://github.com/nilaoda/N_m3u8DL-RE';
  @override
  ReleaseSource get release => ReleaseSource(
        repo: 'nilaoda/N_m3u8DL-RE',
        windowsAsset: RegExp(r'_win-x64_.*\.zip$'),
        macX64Asset: RegExp(r'_osx-x64_.*\.tar\.gz$'),
        macArmAsset: RegExp(r'_osx-arm64_.*\.tar\.gz$'),
      );

  @override
  List<String> buildArgs(DownloadTask task, EngineContext ctx) {
    final name = safeFileName(task.title ?? 'video_${task.id}');
    final args = <String>[
      task.url,
      '--save-dir',
      ctx.outputDir,
      '--save-name',
      name,
      '--tmp-dir',
      ctx.tempDir,
      '--auto-select',
      '--no-log',
      '--no-ansi-color',
      '-M',
      'format=${ctx.prefs.container}',
      '--thread-count',
      '${ctx.prefs.threads}',
      '--download-retry-count',
      '${ctx.prefs.retries}',
    ];
    if (ctx.prefs.rateLimit.isNotEmpty) args.addAll(['-R', ctx.prefs.rateLimit]);
    if (ctx.ffmpegPath != null) {
      args.addAll(['--ffmpeg-binary-path', ctx.ffmpegPath!]);
    }
    for (final e in task.headers.entries) {
      if (e.key.toLowerCase() == 'cookie') continue;
      args.addAll(['-H', '${e.key}: ${e.value}']);
    }
    final cookie = ctx.cookieHeader ?? headerValue(task.headers, 'cookie');
    if (cookie.isNotEmpty) args.addAll(['-H', 'Cookie: $cookie']);
    if (ctx.proxy != null && ctx.proxy!.isNotEmpty) {
      args.addAll(['--custom-proxy', ctx.proxy!]);
    }
    args.addAll(ctx.extraArgs);
    return args;
  }

  static final _speed = RegExp(r'(\d+(?:\.\d+)?\s?[KMGT]?i?B(?:ps|/s))');
  static final _eta = RegExp(r'(\d{2}:\d{2}:\d{2})\s*$');

  @override
  void parseLine(String line, ProgressInfo out) {
    if (line.contains('Muxing') || line.contains('混流') || line.contains('合并')) {
      out.merging = true;
    }
    final pc = findPercent(line);
    if (pc != null) out.progress = pc;
    final sp = _speed.firstMatch(line);
    if (sp != null) out.speed = sp.group(1);
    final eta = _eta.firstMatch(line);
    if (eta != null) out.eta = eta.group(1);
  }

  @override
  bool looksFailed(List<String> log) => log.any(
      (l) => l.contains('ERROR') || l.contains('失败') || l.contains('Failed'));
}

// ─────────────────────────── aria2 ───────────────────────────

class Aria2Engine extends Engine {
  @override
  String get id => 'aria2';
  @override
  String get name => 'aria2';
  @override
  String get description => '直链多线程下载（.mp4、.zip 等文件地址）';
  @override
  String get binaryName => 'aria2c';
  @override
  String get homepage => 'https://github.com/aria2/aria2';
  @override
  ReleaseSource get release => ReleaseSource(
        repo: 'aria2/aria2',
        windowsAsset: RegExp(r'-win-64bit-build\d+\.zip$'),
        // macOS 没有官方二进制，用 Homebrew 安装：brew install aria2
      );

  @override
  List<String> buildArgs(DownloadTask task, EngineContext ctx) {
    final args = <String>[
      '-d',
      ctx.outputDir,
      '-x',
      '${ctx.prefs.threads > 16 ? 16 : ctx.prefs.threads}',
      '-s',
      '${ctx.prefs.threads}',
      '-k',
      '1M',
      '--max-tries=${ctx.prefs.retries}',
      '-c',
      '--file-allocation=none',
      '--summary-interval=1',
      '--console-log-level=warn',
      '--enable-color=false',
      '--auto-file-renaming=true',
    ];
    if (ctx.prefs.rateLimit.isNotEmpty) args.add('--max-download-limit=${ctx.prefs.rateLimit}');
    if (task.title != null && task.title!.trim().isNotEmpty) {
      args.addAll(['-o', safeFileName(task.title!) + (_ext(task.url) ?? '')]);
    }
    if (ctx.cookieFile != null) args.add('--load-cookies=${ctx.cookieFile}');
    for (final e in task.headers.entries) {
      if (e.key.toLowerCase() == 'cookie' && ctx.cookieFile != null) continue;
      args.add('--header=${e.key}: ${e.value}');
    }
    // 有的网站会拦 aria2 默认的标识（返回 403），没有指定时假装成普通浏览器喵～
    if (headerValue(task.headers, 'user-agent').isEmpty) {
      args.add('--user-agent=$browserUserAgent');
    }
    if (ctx.proxy != null && ctx.proxy!.isNotEmpty) {
      args.add('--all-proxy=${ctx.proxy}');
    }
    args.addAll(ctx.extraArgs);
    args.add(task.url);
    return args;
  }

  static final _dl = RegExp(r'DL:(\S+?)(?:\s|\])');
  static final _eta = RegExp(r'ETA:(\S+?)\]');
  static final _done = RegExp(r'Download complete:\s*(.+)$');

  @override
  void parseLine(String line, ProgressInfo out) {
    final d = _done.firstMatch(line);
    if (d != null) {
      out.outputFile = d.group(1)!.trim();
      out.progress = 1;
      return;
    }
    if (!line.contains('[#')) return;
    final pc = findPercent(line);
    if (pc != null) out.progress = pc;
    final sp = _dl.firstMatch(line);
    if (sp != null) out.speed = '${sp.group(1)}/s';
    final eta = _eta.firstMatch(line);
    if (eta != null) out.eta = eta.group(1);
  }
}

// ─────────────────────────── ffmpeg（只做合并/转码，不是下载内核）───────────────────────────

const ffmpegRelease = ReleaseSource(
  repo: 'BtbN/FFmpeg-Builds',
  tag: 'latest',
  copyWholeDir: true,
);
final ffmpegWindowsAsset = RegExp(r'^ffmpeg-master-latest-win64-lgpl-shared\.zip$');
