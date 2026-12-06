import 'dart:io';

import 'package:path/path.dart' as p;

import '../models.dart';
import 'engine.dart';
import 'others.dart';

/// 画面和声音分开的视频（B站等的 .m4s）：两条地址都下下来，再用 ffmpeg 合成一个 mp4 喵～
/// 浏览器插件嗅探到时直接把两条地址发过来，不用重新打开网页，刷新后视频换了也不怕喵～

String dashVideoPath(EngineContext ctx) => p.join(ctx.tempDir, 'video.m4s');
String dashAudioPath(EngineContext ctx) => p.join(ctx.tempDir, 'audio.m4s');

/// 第一步（装了 aria2）：两条地址一起多线程下载到临时目录喵～
class DashAria2 extends Aria2Engine {
  @override
  String get name => 'aria2';

  @override
  List<String> buildArgs(DownloadTask task, EngineContext ctx) {
    final list = File(p.join(ctx.tempDir, 'dash.txt'));
    list.writeAsStringSync('${task.url}\n  out=video.m4s\n${task.audioUrl}\n  out=audio.m4s\n');
    final args = <String>[
      '-d', ctx.tempDir,
      '-i', list.path,
      '-j', '2',
      '-x', '${ctx.prefs.threads > 16 ? 16 : ctx.prefs.threads}',
      '-s', '${ctx.prefs.threads}',
      '-k', '1M',
      '--max-tries=${ctx.prefs.retries}',
      if (ctx.prefs.rateLimit.isNotEmpty) '--max-download-limit=${ctx.prefs.rateLimit}',
      '-c',
      '--file-allocation=none',
      '--summary-interval=1',
      '--console-log-level=warn',
      '--enable-color=false',
      '--allow-overwrite=true',
      '--auto-file-renaming=false',
    ];
    for (final e in task.headers.entries) {
      args.add('--header=${e.key}: ${e.value}');
    }
    if (headerValue(task.headers, 'user-agent').isEmpty) {
      args.add('--user-agent=$browserUserAgent');
    }
    if (ctx.proxy != null && ctx.proxy!.isNotEmpty) args.add('--all-proxy=${ctx.proxy}');
    return args;
  }

  @override
  void parseLine(String line, ProgressInfo out) {
    super.parseLine(line, out);
    out.outputFile = null; // 临时文件不是最终结果喵～
  }
}

/// ffmpeg：没装 aria2 时直接从网上读两条地址合并；装了 aria2 时合并下好的两个文件喵～
class DashFfmpeg extends Engine {
  DashFfmpeg({required this.output, required this.fromTemp});

  final String output;
  final bool fromTemp;

  @override
  String get id => 'ffmpeg';
  @override
  String get name => 'ffmpeg';
  @override
  String get description => '';
  @override
  String get binaryName => 'ffmpeg';
  @override
  String get homepage => 'https://ffmpeg.org';
  @override
  ReleaseSource? get release => null;

  @override
  List<String> buildArgs(DownloadTask task, EngineContext ctx) {
    final input = <String>[];
    if (fromTemp) {
      input.addAll(['-i', dashVideoPath(ctx), '-i', dashAudioPath(ctx)]);
    } else {
      final h = task.headers.entries
          .where((e) => e.key.toLowerCase() != 'user-agent')
          .map((e) => '${e.key}: ${e.value}\r\n')
          .join();
      final ua = headerValue(task.headers, 'user-agent').ifEmpty(browserUserAgent);
      for (final u in [task.url, task.audioUrl!]) {
        input.addAll(['-user_agent', ua, if (h.isNotEmpty) ...['-headers', h], '-i', u]);
      }
    }
    return [
      '-hide_banner', '-loglevel', 'warning', '-stats', '-y',
      ...input,
      '-map', '0:v:0', '-map', '1:a:0', '-c', 'copy', '-movflags', '+faststart',
      output,
    ];
  }

  @override
  Map<String, String> environment(EngineContext ctx) {
    final env = super.environment(ctx);
    // ffmpeg 读 http_proxy（小写）喵～
    if (ctx.proxy != null && ctx.proxy!.isNotEmpty) env['http_proxy'] = ctx.proxy!;
    return env;
  }

  @override
  void parseLine(String line, ProgressInfo out) {
    if (fromTemp) out.merging = true;
    if (line.contains('time=')) {
      final m = RegExp(r'speed=\s*(\S+)').firstMatch(line);
      if (!fromTemp && m != null) out.speed = m.group(1)!;
      out.progress = -1; // 不知道总长度，只显示在动喵～
    }
  }
}

/// 保存目录里不重名的文件名：标题.mp4、标题 (2).mp4 …喵～
String uniqueOutput(String dir, String title, String ext) {
  final base = safeFileName(title);
  var f = p.join(dir, '$base$ext');
  for (var i = 2; File(f).existsSync(); i++) {
    f = p.join(dir, '$base ($i)$ext');
  }
  return f;
}

extension _IfEmpty on String {
  String ifEmpty(String other) => isEmpty ? other : this;
}
