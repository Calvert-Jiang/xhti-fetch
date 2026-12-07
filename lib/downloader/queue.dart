import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../core/paths.dart';
import '../core/settings.dart';
import 'engine_manager.dart';
import 'engines/dash.dart';
import 'engines/engine.dart';
import 'engines/ytdlp.dart';
import 'models.dart';
import 'router.dart';
import 'stores.dart';

class DownloadQueue extends ChangeNotifier {
  DownloadQueue(this.settings, this.engines, this.accounts, this.rules);

  final AppSettings settings;
  final EngineManager engines;
  final AccountStore accounts;
  final RuleStore rules;

  final List<DownloadTask> tasks = [];
  final Map<String, Process> _procs = {};
  final Set<String> _canceled = {};
  Timer? _saveTimer;
  Timer? _notifyTimer;

  int get activeCount => tasks.where((t) => t.status.isActive).length;

  Future<void> load() async {
    final f = AppPaths.tasksFile;
    if (!f.existsSync()) return;
    try {
      final list = jsonDecode(await f.readAsString()) as List;
      tasks
        ..clear()
        ..addAll(list.map((e) => DownloadTask.fromJson(Map<String, dynamic>.from(e))));
    } catch (_) {}
  }

  void _changed({bool persist = false}) {
    // 进度更新很频繁，最多每 150ms 刷新一次界面
    _notifyTimer ??= Timer(const Duration(milliseconds: 150), () {
      _notifyTimer = null;
      notifyListeners();
    });
    if (persist) {
      _saveTimer?.cancel();
      _saveTimer = Timer(const Duration(milliseconds: 500), _save);
    }
  }

  Future<void> _save() async {
    await writeJsonAtomic(
        AppPaths.tasksFile, jsonEncode(tasks.map((t) => t.toJson()).toList()));
  }

  /// 从一段文字里找出所有网址（去掉结尾的中文标点）喵～
  static List<String> extractUrls(String text) => RegExp(r'https?://[^\s"<>]+')
      .allMatches(text)
      .map((m) => m.group(0)!.replaceFirst(RegExp(r'[，。、；）)]+$'), ''))
      .toSet()
      .toList();

  /// 添加任务。urls 可以是一段粘贴的文字，里面每个网址都会变成一个任务。
  List<DownloadTask> addFromText(
    String text, {
    String? quality,
    String? codec,
    bool? playlist,
    String playlistItems = '',
    String? engine,
    String? accountId,
  }) {
    return [
      for (final u in extractUrls(text))
        add(u,
            quality: quality,
            codec: codec,
            playlist: playlist,
            playlistItems: playlistItems,
            engine: engine,
            accountId: accountId),
    ];
  }

  DownloadTask add(
    String url, {
    String? quality,
    String? codec,
    bool? playlist,
    String playlistItems = '',
    String? engine,
    String? accountId,
    Map<String, String> headers = const {},
    String? audioUrl,
    String? title,
  }) {
    final t = DownloadTask(
      id: newId(),
      url: url.trim(),
      outputDir: settings.downloadDir,
      quality: quality ?? settings.defaultQuality,
      codec: codec ?? settings.codec,
      playlist: playlist ?? settings.allowPlaylist,
      playlistItems: playlistItems.trim(),
      subs: settings.wantSubs,
      danmaku: settings.wantDanmaku,
      cover: settings.wantCover,
      engineOverride: engine,
      accountId: accountId,
      headers: headers,
      audioUrl: audioUrl,
      title: title,
    );
    tasks.insert(0, t);
    _changed(persist: true);
    if (title == null) _probe(t);
    _pump();
    return t;
  }

  /// 文档网页存 PDF 的任务：由内置浏览器来做，这里只记一笔、显示进度喵～
  DownloadTask addCapture(String url, {String? title}) {
    final t = DownloadTask(
      id: newId(),
      url: url,
      outputDir: settings.downloadDir,
      engineOverride: captureEngine,
      title: title,
      status: TaskStatus.running,
    )..engineUsed = '网页存 PDF';
    tasks.insert(0, t);
    _changed(persist: true);
    return t;
  }

  static const captureEngine = 'pdf';

  /// 存 PDF 的任务要重试时，交给内置浏览器重新打开那一页喵～
  void Function(String url)? onCaptureRetry;

  bool wasCanceled(DownloadTask t) => _canceled.contains(t.id);

  /// 存 PDF 的进度变了，刷新界面；结束时顺便存盘喵～
  void captureChanged(DownloadTask t) {
    if (!t.status.isActive) _canceled.remove(t.id);
    _changed(persist: !t.status.isActive);
  }

  void retry(DownloadTask t) {
    if (t.status.isActive) return;
    if (t.engineOverride == captureEngine) {
      tasks.remove(t);
      _changed(persist: true);
      onCaptureRetry?.call(t.url);
      return;
    }
    t.status = TaskStatus.queued;
    t.error = null;
    _changed(persist: true);
    _pump();
  }

  Future<void> cancel(DownloadTask t) async {
    if (t.status == TaskStatus.queued) {
      t.status = TaskStatus.canceled;
      _changed(persist: true);
      return;
    }
    if (!t.status.isActive) return;
    _canceled.add(t.id);
    final proc = _procs[t.id];
    if (proc != null) await _killTree(proc);
  }

  Future<void> remove(DownloadTask t) async {
    await cancel(t);
    tasks.remove(t);
    _changed(persist: true);
  }

  void clearFinished() {
    tasks.removeWhere((t) => t.status == TaskStatus.done || t.status == TaskStatus.canceled);
    _changed(persist: true);
  }

  /// 程序退出前调用：结束所有下载进程，并马上存一次任务列表喵～
  /// 没下完的任务下次打开会显示「点重试继续」，已下的部分大多能续传喵～
  Future<void> stopAll() async {
    _saveTimer?.cancel();
    await _save();
    await Future.wait(_procs.values.toList().map(_killTree))
        .timeout(const Duration(seconds: 3), onTimeout: () => []);
  }

  Future<void> _killTree(Process proc) async {
    try {
      if (Platform.isWindows) {
        // yt-dlp 会再开 ffmpeg 子进程，要连子进程一起结束
        await Process.run('taskkill', ['/PID', '${proc.pid}', '/T', '/F']);
      } else {
        await Process.run('pkill', ['-TERM', '-P', '${proc.pid}']);
        proc.kill(ProcessSignal.sigterm);
      }
    } catch (_) {
      proc.kill();
    }
  }

  void _pump() {
    while (activeCount < settings.concurrency) {
      final next = tasks.reversed.where((t) => t.status == TaskStatus.queued).firstOrNull;
      if (next == null) return;
      next.status = TaskStatus.running;
      unawaited(_run(next));
    }
  }

  /// 根据任务设置找出要用的账号（'none' = 不登录）。
  SiteAccount? _accountFor(DownloadTask t, SiteRule? rule) {
    if (t.accountId == 'none') return null;
    if (t.accountId != null) return accounts.byId(t.accountId);
    if (rule?.accountId != null) return accounts.byId(rule!.accountId);
    return accounts.forUrl(t.url);
  }

  Future<void> _run(DownloadTask t) async {
    await engines.ready;
    t.resetForRun();
    t.status = TaskStatus.running;
    _changed(persist: true);

    final rule = rules.match(t.url);
    final plan = planFor(t, rule);
    final account = _accountFor(t, rule);
    final cookieFile = account != null ? await accounts.writeCookieFile(account) : null;
    final cookieHeader = account != null
        ? accounts.cookieHeader(account, t.url)
        : (headerValue(t.headers, 'cookie').isNotEmpty ? headerValue(t.headers, 'cookie') : null);

    if (rule != null) t.addLog('» 使用规则「${rule.name}」');
    if (account != null) t.addLog('» 使用账号「${account.name}」（${account.domain}）');

    final tempDir = p.join(AppPaths.temp.path, t.id);
    Directory(tempDir).createSync(recursive: true);
    Directory(t.outputDir).createSync(recursive: true);

    var success = false;
    if (t.audioUrl != null) {
      success = await _runDash(
        t,
        EngineContext(
          outputDir: t.outputDir,
          tempDir: tempDir,
          ffmpegPath: engines.ffmpegPath,
          proxy: settings.proxy,
          prefs: _prefs(),
        ),
      );
    }
    for (final id in t.audioUrl != null ? const <String>[] : plan.engines) {
      if (_canceled.contains(t.id)) break;
      final engine = engineById(id);
      if (engine == null) continue;
      final bin = engines.pathOf(id);
      if (bin == null) {
        t.attempts.add('${engine.name}：未安装，跳过');
        t.addLog('» ${engine.name} 未安装，跳过');
        continue;
      }
      t.engineUsed = engine.name;
      t.progress = -1;
      t.speed = '';
      t.eta = '';
      t.status = TaskStatus.running;
      _changed();

      final ctx = EngineContext(
        outputDir: t.outputDir,
        tempDir: tempDir,
        cookieFile: cookieFile,
        cookieHeader: cookieHeader?.isEmpty == true ? null : cookieHeader,
        ffmpegPath: engines.ffmpegPath,
        aria2Path: engines.pathOf('aria2'),
        proxy: settings.proxy,
        allowPlaylist: t.playlist,
        prefs: _prefs(),
        extraArgs: splitArgs(rule?.extraArgs[id] ?? ''),
      );
      final ok = await _runEngine(t, engine, bin, ctx);
      if (_canceled.contains(t.id)) break;
      if (ok && engine is YtDlpEngine && YtDlpEngine.splitDanmaku(t, ctx)) {
        t.addLog('» 单独下载弹幕');
        if (!await _runEngine(t, YtDlpDanmaku(), bin, ctx)) t.addLog('» 弹幕下载失败，视频已保存');
      }
      if (ok) {
        t.attempts.add('${engine.name}：成功');
        success = true;
        break;
      }
      final reason = _lastError(t.log);
      t.attempts.add('${engine.name}：失败${reason.isEmpty ? '' : '（$reason）'}');
      if (plan.engines.last != id) t.addLog('» ${engine.name} 失败，切换到下一个内核');
    }

    try {
      Directory(tempDir).deleteSync(recursive: true);
    } catch (_) {}

    if (_canceled.remove(t.id)) {
      t.status = TaskStatus.canceled;
    } else if (success) {
      t.status = TaskStatus.done;
      t.progress = 1;
      t.speed = '';
      t.eta = '';
    } else {
      t.status = TaskStatus.failed;
      t.error = t.attempts.isEmpty
          ? '没有可用的内核，请在「内核」页面安装'
          : (t.attempts.every((a) => a.contains('未安装'))
              ? '所需内核均未安装：${plan.engines.map((e) => engineById(e)?.name ?? e).join('、')}'
              : _lastError(t.log).ifEmpty('所有内核均下载失败，请查看详细日志'));
    }
    _changed(persist: true);
    notifyListeners();
    _pump();
  }

  DownloadPrefs _prefs() => DownloadPrefs(
        fileName: settings.fileName,
        container: settings.container,
        audioFormat: settings.audioFormat,
        audioCodec: settings.audioCodec,
        subLangs: settings.subLangs,
        embedSubs: settings.embedSubs,
        embedCover: settings.embedCover,
        archiveFile: settings.skipDownloaded ? p.join(AppPaths.root.path, 'downloaded.txt') : null,
        rateLimit: settings.rateLimit,
        threads: settings.threads,
        retries: settings.retries,
      );

  /// 画面 + 声音两条地址：装了 aria2 就先多线程下到临时目录再合并，没装就让 ffmpeg 直接边读边合并喵～
  Future<bool> _runDash(DownloadTask t, EngineContext ctx) async {
    final ff = engines.ffmpegPath;
    if (ff == null) {
      t.attempts.add('ffmpeg：未安装');
      t.addLog('» 合并音视频需要 ffmpeg，请在「内核」页面安装');
      return false;
    }
    final out = uniqueOutput(t.outputDir, t.title ?? 'video', '.mp4');
    final aria = engines.pathOf('aria2');
    var ok = false;
    if (aria != null) {
      t.engineUsed = 'aria2';
      ok = await _runEngine(t, DashAria2(), aria, ctx) &&
          File(dashVideoPath(ctx)).existsSync() &&
          File(dashAudioPath(ctx)).existsSync();
      if (_canceled.contains(t.id)) return false;
      if (ok) {
        t.status = TaskStatus.merging;
        t.progress = -1;
        t.speed = '';
        t.eta = '';
        _changed();
        ok = await _runEngine(t, DashFfmpeg(output: out, fromTemp: true), ff, ctx);
      } else {
        t.addLog('» aria2 失败，改用 ffmpeg 直接下载');
      }
    }
    if (!ok && !_canceled.contains(t.id)) {
      t.engineUsed = 'ffmpeg';
      t.status = TaskStatus.running;
      ok = await _runEngine(t, DashFfmpeg(output: out, fromTemp: false), ff, ctx);
    }
    ok = ok && File(out).existsSync() && File(out).lengthSync() > 0;
    if (ok) {
      t.outputFile = out;
      t.attempts.add('${t.engineUsed}：成功');
    } else {
      t.attempts.add('${t.engineUsed}：失败（${_lastError(t.log).ifEmpty('地址可能已失效，请刷新网页后重试')}）');
      try {
        if (File(out).existsSync()) File(out).deleteSync();
      } catch (_) {}
    }
    return ok;
  }

  Future<bool> _runEngine(DownloadTask t, Engine engine, String bin, EngineContext ctx) async {
    final args = engine.buildArgs(t, ctx);
    t.addLog('» ${engine.name} ${args.map(_quoteForLog).join(' ')}');
    final Process proc;
    try {
      proc = await Process.start(bin, args,
          workingDirectory: ctx.outputDir, environment: engine.environment(ctx));
    } catch (e) {
      t.addLog('启动失败：$e');
      return false;
    }
    _procs[t.id] = proc;
    final start = t.log.length;
    var files = 0;

    void onLine(String raw) {
      var line = stripAnsi(raw).trimRight();
      // 粘在一起的进度条只留结尾，日志里不要一大坨喵～
      if (line.length > 600) line = '…${line.substring(line.length - 300)}';
      if (line.trim().isEmpty) return;
      final info = ProgressInfo();
      engine.parseLine(line, info);
      // 进度行太多，只把非进度的行放进日志
      final isProgress = info.progress != null && info.title == null && info.outputFile == null;
      if (!isProgress) t.addLog(line);
      if (info.progress != null) t.progress = info.progress!;
      if (info.speed != null) t.speed = info.speed!;
      if (info.eta != null) t.eta = info.eta!;
      if (info.title != null && info.title!.isNotEmpty) t.title = info.title;
      if (info.outputFile != null) t.outputFile = info.outputFile;
      if (info.fileDone) {
        files++;
        t.speed = '已下载 $files 个文件';
      }
      if (info.merging) t.status = TaskStatus.merging;
      _changed();
    }

    // 还没换行的半截输出：只用来更新进度，不写日志喵～
    void onPartial(String tail) {
      final info = ProgressInfo();
      engine.parseLine(stripAnsi(tail), info);
      if (info.progress == null) return;
      t.progress = info.progress!;
      if (info.speed != null) t.speed = info.speed!;
      if (info.eta != null) t.eta = info.eta!;
      _changed();
    }

    final done = Future.wait([
      _pipe(proc.stdout, onLine, onPartial),
      _pipe(proc.stderr, onLine, onPartial),
    ]);
    final code = await proc.exitCode;
    await done.catchError((_) => <void>[]);
    _procs.remove(t.id);
    t.addLog('» 退出码 $code');
    final runLog = t.log.sublist(start.clamp(0, t.log.length));
    return code == 0 && !engine.looksFailed(runLog);
  }

  /// 按换行和回车切行（很多内核用 \r 刷新同一行进度条）喵～
  /// lux 输出不是终端时，进度条之间什么都不加，所以没等到换行也要先读进度喵～
  Future<void> _pipe(
    Stream<List<int>> s,
    void Function(String) onLine,
    void Function(String) onPartial,
  ) async {
    var buf = '';
    await for (final chunk in s.transform(const Utf8Decoder(allowMalformed: true))) {
      buf += chunk;
      final parts = buf.split(RegExp(r'[\r\n]'));
      buf = parts.removeLast();
      parts.forEach(onLine);
      if (buf.isNotEmpty) {
        // 一直不换行的进度条只留最后一小段，免得越积越长喵～
        if (buf.length > 4000) buf = buf.substring(buf.length - 400);
        onPartial(buf.length > 240 ? buf.substring(buf.length - 240) : buf);
      }
    }
    if (buf.isNotEmpty) onLine(buf);
  }

  String _quoteForLog(String a) {
    // 日志里不显示 Cookie 内容
    if (a.toLowerCase().startsWith('cookie:') || a.contains('=') && a.contains(';')) {
      return '"<cookie 已隐藏>"';
    }
    return a.contains(' ') ? '"$a"' : a;
  }

  String _lastError(List<String> log) {
    for (final l in log.reversed) {
      final s = l.trim();
      if (s.startsWith('ERROR:')) return s.substring(6).trim();
      if (s.toLowerCase().contains('error')) {
        return s.length > 160 ? '${s.substring(0, 160)}…' : s;
      }
    }
    return '';
  }

  /// 加任务后先用 yt-dlp 读一下标题和封面（失败也没关系）。
  Future<void> _probe(DownloadTask t) async {
    await engines.ready;
    final bin = engines.pathOf('ytdlp');
    if (bin == null) return;
    // 直链文件和 m3u8 没有标题封面可读；其他网址不管最后用哪个内核，都先用 yt-dlp 读一下喵～
    final plan = planFor(t, rules.match(t.url));
    if (plan.engines.first == 'aria2' || plan.engines.first == 'm3u8') return;
    try {
      final account = _accountFor(t, rules.match(t.url));
      final args = [
        '--ignore-config',
        '-J',
        '--no-playlist',
        '--flat-playlist',
        if (account != null) ...['--cookies', await accounts.writeCookieFile(account)],
        if (settings.proxy.isNotEmpty) ...['--proxy', settings.proxy],
        '--',
        t.url,
      ];
      final r = await Process.run(bin, args,
              environment: const {'PYTHONIOENCODING': 'utf-8', 'PYTHONUTF8': '1'},
              stdoutEncoding: const Utf8Codec(allowMalformed: true),
              stderrEncoding: const Utf8Codec(allowMalformed: true))
          .timeout(const Duration(seconds: 45));
      if (r.exitCode != 0) return;
      final m = jsonDecode(r.stdout as String) as Map<String, dynamic>;
      t.title ??= m['title'] as String?;
      t.thumbnail ??= m['thumbnail'] as String?;
      _changed(persist: true);
    } catch (_) {}
  }
}

extension on String {
  String ifEmpty(String other) => isEmpty ? other : this;
}
