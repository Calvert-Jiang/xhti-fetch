import 'package:path/path.dart' as p;

import '../models.dart';
import 'engine.dart';

class YtDlpEngine extends Engine {
  @override
  String get id => 'ytdlp';
  @override
  String get name => 'yt-dlp';
  @override
  String get description => '通用下载内核，支持上千个视频网站';
  @override
  String get binaryName => 'yt-dlp';
  @override
  List<String> get altNames => const ['yt-dlp_macos'];
  @override
  String get homepage => 'https://github.com/yt-dlp/yt-dlp';
  @override
  bool get supportsQuality => true;
  @override
  ReleaseSource get release => ReleaseSource(
        repo: 'yt-dlp/yt-dlp',
        windowsAsset: RegExp(r'^yt-dlp\.exe$'),
        macX64Asset: RegExp(r'^yt-dlp_macos$'),
        macArmAsset: RegExp(r'^yt-dlp_macos$'),
      );

  static String formatFor(String quality) => switch (quality) {
        'audio' => 'ba/b',
        'best' => 'bv*+ba/b',
        _ => 'bv*[height<=$quality]+ba/b[height<=$quality]/bv*+ba/b',
      };

  static String _template(String fileName) => switch (fileName) {
        'title' => '%(title).150B.%(ext)s',
        'uploader_title' => '%(uploader,channel,creator|未知作者).40B - %(title).120B.%(ext)s',
        'date_title' => '%(upload_date>%Y-%m-%d|)s %(title).120B.%(ext)s',
        _ => '%(title).120B [%(id)s].%(ext)s',
      };

  /// 字幕语言：B站的 AI 字幕叫 ai-zh；弹幕在 yt-dlp 里是一种叫 danmaku 的「字幕」喵～
  static String _subLangs(DownloadTask task, DownloadPrefs prefs, {required bool danmaku}) {
    final langs = <String>[
      if (task.subs)
        ...switch (prefs.subLangs) {
          'zh_en' => ['zh.*', 'ai-zh', 'en.*'],
          'all' => ['all', '-live_chat', if (!danmaku) '-danmaku'],
          _ => ['zh.*', 'ai-zh'],
        },
      if (danmaku && !(task.subs && prefs.subLangs == 'all')) 'danmaku',
    ];
    return langs.join(',');
  }

  /// B站弹幕 xml 是裸 deflate 压缩，aria2 解不开；装了 aria2 时视频照样用它加速，弹幕下完视频后单独补喵～
  static bool splitDanmaku(DownloadTask task, EngineContext ctx) => task.danmaku && ctx.aria2Path != null;

  @override
  List<String> buildArgs(DownloadTask task, EngineContext ctx) {
    final prefs = ctx.prefs;
    final danmaku = task.danmaku && !splitDanmaku(task, ctx); // 这一次要不要顺便下弹幕喵～
    final vcodec = switch (task.codec) {
      'h265' => 'vcodec:h265',
      'av1' => 'vcodec:av01',
      'any' => '',
      _ => 'vcodec:h264',
    };
    final acodec = switch (prefs.audioCodec) {
      'opus' => 'acodec:opus',
      'any' => '',
      _ => 'acodec:aac',
    };
    final args = <String>[
      '--ignore-config',
      '--newline',
      '--no-colors',
      '--progress',
      '--progress-template',
      'download:[XP]%(progress._percent_str)s|%(progress._speed_str)s|%(progress._eta_str)s',
      '--print',
      'before_dl:[XT]%(title)s',
      '--print',
      'after_move:[XF]%(filepath)s',
      '--no-simulate',
      ctx.allowPlaylist ? '--yes-playlist' : '--no-playlist',
      '-P',
      ctx.outputDir,
      '-P',
      'temp:${ctx.tempDir}',
      '-o',
      _template(prefs.fileName),
      '-f',
      formatFor(task.quality),
      // 同样清晰度下优先用户选的编码（默认 H.264：Windows 自带播放器和剪辑软件对 AV1 支持不好）喵～
      '-S',
      ['res', vcodec, 'fps', acodec].where((e) => e.isNotEmpty).join(','),
      '-R', '${prefs.retries}',
      '--fragment-retries', '${prefs.retries}',
    ];
    if (ctx.allowPlaylist && task.playlistItems.isNotEmpty) {
      args.addAll(['-I', task.playlistItems]);
    }
    if (task.quality == 'audio') {
      args.addAll(['-x', '--audio-format', prefs.audioFormat, '--audio-quality', '0']);
    } else {
      args.addAll(['--merge-output-format', prefs.container == 'mkv' ? 'mkv' : 'mp4/mkv']);
    }
    // 字幕和弹幕：都另存成文件；选了「嵌入」时字幕再放进视频里（弹幕是 xml，放不进去）喵～
    final langs = _subLangs(task, prefs, danmaku: danmaku);
    if (langs.isNotEmpty) {
      args.addAll(['--write-subs', '--sub-langs', langs]);
      if (task.subs) args.add('--write-auto-subs');
      // yt-dlp 会把选到的「字幕」全塞进视频，弹幕 xml 塞不进去会报错，所以下弹幕时字幕只另存喵～
      if (task.subs && !danmaku && prefs.embedSubs && task.quality != 'audio') args.add('--embed-subs');
    }
    if (task.cover) {
      args.addAll(prefs.embedCover
          ? ['--embed-thumbnail', '--convert-thumbnails', 'jpg']
          : ['--write-thumbnail', '--convert-thumbnails', 'jpg']);
    }
    if (prefs.rateLimit.isNotEmpty) args.addAll(['-r', prefs.rateLimit]);
    if (prefs.archiveFile != null) args.addAll(['--download-archive', prefs.archiveFile!]);
    if (ctx.ffmpegPath != null) {
      args.addAll(['--ffmpeg-location', p.dirname(ctx.ffmpegPath!)]);
    }
    final n = '${prefs.threads}';
    if (ctx.aria2Path != null) {
      // 普通文件交给 aria2 多线程；m3u8 / dash 分段还是用自带的喵～
      final x = prefs.threads > 16 ? 16 : prefs.threads; // aria2 每台服务器最多 16 个连接喵～
      args.addAll([
        '--downloader', 'aria2c',
        '--downloader', 'm3u8,dash:native',
        '--downloader-args',
        'aria2c:-x $x -s $n -k 1M --summary-interval=1 --console-log-level=warn --file-allocation=none'
            '${prefs.rateLimit.isEmpty ? '' : ' --max-download-limit=${prefs.rateLimit}'}',
        '-N', n,
      ]);
    } else {
      args.addAll(['-N', n]);
    }
    if (ctx.cookieFile != null) args.addAll(['--cookies', ctx.cookieFile!]);
    if (ctx.proxy != null && ctx.proxy!.isNotEmpty) {
      args.addAll(['--proxy', ctx.proxy!]);
    }
    for (final e in task.headers.entries) {
      if (e.key.toLowerCase() == 'cookie' && ctx.cookieFile != null) continue;
      args.addAll(['--add-header', '${e.key}:${e.value}']);
    }
    args.addAll(ctx.extraArgs);
    args.addAll(['--', task.url]);
    return args;
  }

  @override
  void parseLine(String line, ProgressInfo out) {
    if (line.startsWith('[XP]')) {
      final parts = line.substring(4).split('|');
      out.progress = findPercent(parts[0]);
      if (parts.length > 1) out.speed = _clean(parts[1]);
      if (parts.length > 2) out.eta = _clean(parts[2]);
    } else if (line.startsWith('[XT]')) {
      out.title = line.substring(4).trim();
    } else if (line.startsWith('[XF]')) {
      out.outputFile = line.substring(4).trim();
    } else if (line.startsWith('[#') && line.contains('DL:')) {
      // aria2 的进度行：[#cd526f 3.4MiB/5.1MiB(66%) CN:3 DL:4.8MiB ETA:1s]喵～
      out.progress = findPercent(line);
      final dl = RegExp(r'DL:(\S+?)(?:\s|\])').firstMatch(line);
      if (dl != null) out.speed = '${dl.group(1)}/s';
      final eta = RegExp(r'ETA:(\S+?)\]').firstMatch(line);
      if (eta != null) out.eta = eta.group(1);
    } else if (line.startsWith('[Merger]') ||
        line.startsWith('[ExtractAudio]') ||
        line.startsWith('[VideoConvertor]') ||
        line.startsWith('[FixupM3u8]') ||
        line.startsWith('[EmbedSubtitle]') ||
        line.startsWith('[EmbedThumbnail]')) {
      out.merging = true;
    }
  }

  String _clean(String s) {
    final t = s.trim();
    return (t == 'NA' || t == 'Unknown' || t.startsWith('Unknown')) ? '' : t;
  }

  @override
  bool looksFailed(List<String> log) =>
      !log.any((l) => l.startsWith('[XF]')) &&
      log.any((l) => l.startsWith('ERROR:'));
}

/// 只下弹幕：不下视频、不借 aria2，文件名和视频一致喵～
/// 不带 --download-archive，不然刚下完的视频会被当成「下过了」直接跳过喵～
class YtDlpDanmaku extends YtDlpEngine {
  @override
  String get name => 'yt-dlp';

  @override
  List<String> buildArgs(DownloadTask task, EngineContext ctx) => [
        '--ignore-config',
        '--newline',
        '--no-colors',
        '--skip-download',
        '--write-subs',
        '--sub-langs', 'danmaku',
        ctx.allowPlaylist ? '--yes-playlist' : '--no-playlist',
        if (ctx.allowPlaylist && task.playlistItems.isNotEmpty) ...['-I', task.playlistItems],
        '-P', ctx.outputDir,
        '-P', 'temp:${ctx.tempDir}',
        '-o', YtDlpEngine._template(ctx.prefs.fileName),
        '-R', '${ctx.prefs.retries}',
        if (ctx.cookieFile != null) ...['--cookies', ctx.cookieFile!],
        if (ctx.proxy != null && ctx.proxy!.isNotEmpty) ...['--proxy', ctx.proxy!],
        for (final e in task.headers.entries)
          if (!(e.key.toLowerCase() == 'cookie' && ctx.cookieFile != null)) ...['--add-header', '${e.key}:${e.value}'],
        '--',
        task.url,
      ];

  @override
  void parseLine(String line, ProgressInfo out) {} // 不改任务的标题、进度和文件喵～

  @override
  bool looksFailed(List<String> log) => false;
}
