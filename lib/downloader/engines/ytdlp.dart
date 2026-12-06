import 'package:path/path.dart' as p;

import '../models.dart';
import 'engine.dart';

class YtDlpEngine extends Engine {
  @override
  String get id => 'ytdlp';
  @override
  String get name => 'yt-dlp';
  @override
  String get description => '通用主力，支持上千个视频网站';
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

  @override
  List<String> buildArgs(DownloadTask task, EngineContext ctx) {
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
      '%(title).120B [%(id)s].%(ext)s',
      '-f',
      formatFor(task.quality),
      // 同样清晰度下优先用户选的编码（默认 H.264：Windows 自带播放器和剪辑软件对 AV1 支持不好）喵～
      '-S',
      switch (task.codec) {
        'h265' => 'res,fps,vcodec:h265,acodec:aac',
        'av1' => 'res,fps,vcodec:av01,acodec:aac',
        'any' => 'res,fps',
        _ => 'res,fps,vcodec:h264,acodec:aac',
      },
    ];
    if (task.quality == 'audio') {
      args.addAll(['-x', '--audio-format', 'm4a']);
    } else {
      args.addAll(['--merge-output-format', 'mp4/mkv']);
    }
    if (ctx.ffmpegPath != null) {
      args.addAll(['--ffmpeg-location', p.dirname(ctx.ffmpegPath!)]);
    }
    if (ctx.aria2Path != null) {
      // 普通文件交给 aria2 多线程；m3u8 / dash 分段还是用自带的，并发 8 段喵～
      args.addAll([
        '--downloader', 'aria2c',
        '--downloader', 'm3u8,dash:native',
        '--downloader-args',
        'aria2c:-x 16 -s 16 -k 1M --summary-interval=1 --console-log-level=warn --file-allocation=none',
        '-N', '8',
      ]);
    } else {
      args.addAll(['-N', '8']);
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
        line.startsWith('[FixupM3u8]')) {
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
