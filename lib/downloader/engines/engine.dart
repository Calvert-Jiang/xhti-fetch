import 'dart:io';

import '../models.dart';

/// 内核运行时需要的环境：登录 Cookie、ffmpeg 位置、代理、保存目录等。
class EngineContext {
  EngineContext({
    required this.outputDir,
    required this.tempDir,
    this.cookieFile,
    this.cookieHeader,
    this.ffmpegPath,
    this.aria2Path,
    this.proxy,
    this.extraArgs = const [],
    this.allowPlaylist = false,
    this.prefs = const DownloadPrefs(),
  });

  final String outputDir;
  final String tempDir;

  /// Netscape 格式的 cookies.txt（yt-dlp、gallery-dl、aria2 用）。
  final String? cookieFile;

  /// 「a=1; b=2」形式（lux、N_m3u8DL-RE 用）。
  final String? cookieHeader;
  final String? ffmpegPath;

  /// 装了 aria2 时，yt-dlp 借它多线程下载（B站等网站快几十倍）喵～
  final String? aria2Path;
  final String? proxy;
  final List<String> extraArgs;
  final bool allowPlaylist;
  final DownloadPrefs prefs;
}

/// 设置里的下载细节，传给各个内核喵～
class DownloadPrefs {
  const DownloadPrefs({
    this.fileName = 'title_id',
    this.container = 'mp4',
    this.audioFormat = 'm4a',
    this.audioCodec = 'aac',
    this.subLangs = 'zh',
    this.embedSubs = true,
    this.embedCover = true,
    this.archiveFile,
    this.rateLimit = '',
    this.threads = 8,
    this.retries = 10,
  });

  final String fileName; // title_id / title / uploader_title / date_title
  final String container; // mp4 / mkv
  final String audioFormat; // m4a / mp3 / opus / flac
  final String audioCodec; // aac / opus / any
  final String subLangs; // zh / zh_en / all
  final bool embedSubs;
  final bool embedCover;
  final String? archiveFile; // 记下下过的视频，下次跳过；null = 不跳过
  final String rateLimit; // '' 不限速，或 5M 这样
  final int threads;
  final int retries;
}

/// 内核每输出一行，解析出来的进度信息。字段为空表示这一行没有该信息。
class ProgressInfo {
  double? progress;
  String? speed;
  String? eta;
  String? title;
  String? outputFile;
  bool merging = false;

  /// 多文件内核（gallery-dl）完成了一个文件。
  bool fileDone = false;
}

/// 从 GitHub Releases 自动安装内核的描述。
class ReleaseSource {
  const ReleaseSource({
    required this.repo,
    this.tag,
    this.windowsAsset,
    this.macX64Asset,
    this.macArmAsset,
    this.copyWholeDir = false,
  });

  final String repo;

  /// 为空则用 latest。
  final String? tag;
  final RegExp? windowsAsset;
  final RegExp? macX64Asset;
  final RegExp? macArmAsset;

  /// 压缩包里可执行文件旁边的 DLL 等也要一起拷（ffmpeg 共享库版）。
  final bool copyWholeDir;
}

abstract class Engine {
  String get id;
  String get name;
  String get description;

  /// 安装到 engines 目录后的文件名（不含 .exe）。
  String get binaryName;

  /// 系统里可能出现的其他名字（例如 yt-dlp_macos）。
  List<String> get altNames => const [];
  List<String> get versionArgs => const ['--version'];
  ReleaseSource? get release;

  /// 官方网站，在「内核」页面里给出。
  String get homepage;

  /// 是否支持画质选择。
  bool get supportsQuality => false;

  List<String> buildArgs(DownloadTask task, EngineContext ctx);

  Map<String, String> environment(EngineContext ctx) {
    final env = <String, String>{
      'PYTHONIOENCODING': 'utf-8',
      'PYTHONUTF8': '1',
      'NO_COLOR': '1',
    };
    // 把 ffmpeg、aria2 所在目录加进 PATH，内核合并音视频、多线程下载时要用喵～
    final dirs = {
      if (ctx.ffmpegPath != null) File(ctx.ffmpegPath!).parent.path,
      if (ctx.aria2Path != null) File(ctx.aria2Path!).parent.path,
    };
    if (dirs.isNotEmpty) {
      final sep = Platform.isWindows ? ';' : ':';
      env['PATH'] = [...dirs, Platform.environment['PATH'] ?? ''].join(sep);
    }
    if (ctx.proxy != null && ctx.proxy!.isNotEmpty) {
      env['HTTP_PROXY'] = ctx.proxy!;
      env['HTTPS_PROXY'] = ctx.proxy!;
    }
    return env;
  }

  void parseLine(String line, ProgressInfo out);

  /// 进程正常退出但其实没下载成功（有的内核出错也返回 0）。
  bool looksFailed(List<String> log) => false;
}

/// 没有指定 User-Agent 时用的普通浏览器标识喵～
const browserUserAgent =
    'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36';

final _ansi = RegExp(r'\x1B\[[0-9;?]*[ -/]*[@-~]');
String stripAnsi(String s) => s.replaceAll(_ansi, '');

final _percent = RegExp(r'(\d{1,3}(?:\.\d+)?)\s?%');
double? findPercent(String line) {
  final m = _percent.allMatches(line).lastOrNull;
  if (m == null) return null;
  final v = double.tryParse(m.group(1)!);
  if (v == null || v > 100) return null;
  return v / 100;
}

String headerValue(Map<String, String> h, String name) {
  for (final e in h.entries) {
    if (e.key.toLowerCase() == name.toLowerCase()) return e.value;
  }
  return '';
}

/// 把用户在规则里写的额外参数拆开（支持双引号）。
List<String> splitArgs(String s) {
  final out = <String>[];
  final re = RegExp(r'"([^"]*)"|(\S+)');
  for (final m in re.allMatches(s)) {
    out.add(m.group(1) ?? m.group(2)!);
  }
  return out;
}

/// 文件名里不能出现的字符替换掉。
String safeFileName(String s, {int max = 120}) {
  var r = s.replaceAll(RegExp(r'[\\/:*?"<>|\r\n\t]'), '_').trim();
  if (r.length > max) r = r.substring(0, max);
  return r.isEmpty ? 'download' : r;
}
