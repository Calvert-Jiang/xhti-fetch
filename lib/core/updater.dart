import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

import 'paths.dart';

/// 程序版本，和 pubspec.yaml 保持一致喵～
const appVersion = '0.2.11';

const _repo = 'Calvert-Jiang/xhti-fetch';
const _dl = 'https://dl.xhti.com.cn/fetch';

enum UpdateStage { idle, downloading, ready, installing, failed }

/// 检查和安装新版本：版本信息和安装包都走 dl.xhti.com.cn（国内加速），不通时退回 GitHub 喵～
class Updater extends ChangeNotifier {
  String? latest; // 比如 0.2.7
  String? notes; // 这一版的更新内容（Markdown）喵～
  bool checking = false;
  String? error;

  UpdateStage stage = UpdateStage.idle;
  double progress = 0; // 0～1，不知道总大小时为 -1 喵～
  String? stageError;
  String speed = '';
  Process? _proc;
  String? _url; // 本平台安装包的下载地址喵～
  String? _fileName;
  String? _downloaded;
  http.Client? _client;

  bool get hasUpdate => latest != null && compareVersions(latest!, appVersion) > 0;
  String get releasePage => 'https://github.com/$_repo/releases/latest';

  /// Windows 装在「程序」里的有卸载程序 unins000.exe；没有就是免安装版喵～
  static bool get _isWindowsInstalled =>
      File(p.join(File(Platform.resolvedExecutable).parent.path, 'unins000.exe')).existsSync();

  static String get _kind => Platform.isWindows
      ? (_isWindowsInstalled ? 'windows-setup' : 'windows-portable')
      : Platform.isMacOS
          ? 'macos'
          : 'linux';

  Future<void> check() async {
    if (checking) return;
    checking = true;
    error = null;
    notifyListeners();
    try {
      await _fetchLatest();
      if (hasUpdate) unawaited(_fetchNotes());
    } catch (e) {
      error = '检查更新失败，请稍后重试';
    } finally {
      checking = false;
      notifyListeners();
    }
  }

  Future<void> _fetchLatest() async {
    // EdgeOne 会长期缓存同一个地址，所以每 5 分钟换一个文件名，和官网用法一样喵～
    final slot = DateTime.now().millisecondsSinceEpoch ~/ 300000;
    try {
      final r = await http.get(Uri.parse('$_dl/latest-$slot.json')).timeout(const Duration(seconds: 15));
      if (r.statusCode == 200) {
        final m = jsonDecode(utf8.decode(r.bodyBytes)) as Map;
        final f = (m['files'] as List).cast<Map>().where((f) => f['kind'] == _kind).firstOrNull;
        if (f != null) {
          latest = '${m['version']}';
          _url = f['url'] as String;
          _fileName = f['name'] as String;
          return;
        }
      }
    } catch (_) {}
    // 加速地址不通时问 GitHub，安装包也从 GitHub 下喵～
    final v = await _githubLatest();
    final name = switch (_kind) {
      'windows-setup' => 'XHTI-Fetch-$v-windows-x64-setup.exe',
      'windows-portable' => 'XHTI-Fetch-$v-windows-x64-portable.zip',
      'macos' => 'XHTI-Fetch-$v-macos-universal.dmg',
      _ => 'XHTI-Fetch-$v-linux-x64.tar.gz',
    };
    latest = v;
    _fileName = name;
    _url = 'https://github.com/$_repo/releases/download/v$v/$name';
  }

  Future<String> _githubLatest() async {
    final c = http.Client();
    try {
      final req = http.Request('GET', Uri.parse(releasePage))
        ..followRedirects = false
        ..headers['User-Agent'] = 'xhti-fetch';
      final r = await c.send(req).timeout(const Duration(seconds: 15));
      final loc = r.headers['location'] ?? '';
      if (!loc.contains('/releases/tag/')) throw 'no tag';
      return _clean(Uri.decodeComponent(loc.split('/releases/tag/').last));
    } finally {
      c.close();
    }
  }

  /// 更新内容只是锦上添花：读不到就不显示喵～
  Future<void> _fetchNotes() async {
    try {
      final r = await http.get(Uri.parse('https://api.github.com/repos/$_repo/releases/tags/v$latest'),
          headers: {'User-Agent': 'xhti-fetch', 'Accept': 'application/vnd.github+json'}).timeout(const Duration(seconds: 15));
      if (r.statusCode != 200) return;
      final body = '${(jsonDecode(utf8.decode(r.bodyBytes)) as Map)['body'] ?? ''}';
      // 下载表格是给网页看的，程序里不需要喵～
      final text = body.split(RegExp(r'^## 下载', multiLine: true)).first.trim();
      // 老版本的说明是提交信息，不是正规的更新内容，不显示喵～
      notes = text.contains('Co-Authored-By') || text.isEmpty ? null : text;
      notifyListeners();
    } catch (_) {}
  }

  /// 下载安装包到临时目录：有 aria2 就用它多线程下载，没有或失败时用普通下载喵～
  Future<void> download({String? aria2}) async {
    if (_url == null || stage == UpdateStage.downloading) return;
    stage = UpdateStage.downloading;
    progress = 0;
    speed = '';
    stageError = null;
    notifyListeners();
    final dir = Directory(p.join(AppPaths.temp.path, 'update'));
    final file = File(p.join(dir.path, _fileName!));
    try {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
      dir.createSync(recursive: true);
      var ok = false;
      if (aria2 != null) ok = await _aria2(aria2, file);
      if (stage == UpdateStage.idle) return; // 用户取消了喵～
      if (!ok) {
        if (file.existsSync()) file.deleteSync();
        await _plain(file);
      }
      _downloaded = file.path;
      stage = UpdateStage.ready;
      progress = 1;
      speed = '';
    } catch (e) {
      if (stage == UpdateStage.idle) return; // 用户取消了喵～
      stage = UpdateStage.failed;
      stageError = '下载失败：$e';
    } finally {
      _client?.close();
      _client = null;
      _proc = null;
      notifyListeners();
    }
  }

  Future<bool> _aria2(String bin, File file) async {
    try {
      _proc = await Process.start(bin, [
        '-d', file.parent.path,
        '-o', p.basename(file.path),
        '-x', '16', '-s', '16', '-k', '1M',
        '--max-tries=5',
        '--file-allocation=none',
        '--summary-interval=1',
        '--console-log-level=warn',
        '--enable-color=false',
        '--allow-overwrite=true',
        '--auto-file-renaming=false',
        '--user-agent=xhti-fetch',
        _url!,
      ]);
      void onLine(String line) {
        // [#cd526f 34MiB/186MiB(18%) CN:16 DL:9.1MiB ETA:16s]喵～
        final pct = RegExp(r'\((\d+)%\)').firstMatch(line);
        if (pct != null) progress = int.parse(pct.group(1)!) / 100;
        final dl = RegExp(r'DL:(\S+?)(?:\s|\])').firstMatch(line);
        if (dl != null) speed = dl.group(1)!.startsWith('0B') ? '' : '${dl.group(1)!.replaceAll('i', '')}/s';
        if (pct != null || dl != null) notifyListeners();
      }

      final lines = const LineSplitter();
      final out = _proc!.stdout.transform(utf8.decoder).transform(lines).listen(onLine);
      final err = _proc!.stderr.transform(utf8.decoder).transform(lines).listen(onLine);
      final code = await _proc!.exitCode;
      await out.cancel();
      await err.cancel();
      return code == 0 && file.existsSync();
    } catch (_) {
      return false;
    }
  }

  Future<void> _plain(File file) async {
    _client = http.Client();
    final res = await _client!.send(http.Request('GET', Uri.parse(_url!))..headers['User-Agent'] = 'xhti-fetch');
    if (res.statusCode != 200) throw '服务器返回 ${res.statusCode}';
    final total = res.contentLength ?? 0;
    final sink = file.openWrite();
    var got = 0;
    var last = DateTime.now();
    var lastGot = 0;
    try {
      await for (final chunk in res.stream) {
        sink.add(chunk);
        got += chunk.length;
        final now = DateTime.now();
        final ms = now.difference(last).inMilliseconds;
        if (ms > 500) {
          speed = '${((got - lastGot) / ms * 1000 / 1048576).toStringAsFixed(1)}MB/s';
          last = now;
          lastGot = got;
          progress = total > 0 ? got / total : -1;
          notifyListeners();
        }
      }
    } finally {
      await sink.close();
    }
    if (total > 0 && got != total) throw '下载不完整';
  }

  void cancelDownload() {
    stage = UpdateStage.idle;
    _client?.close();
    _proc?.kill();
    notifyListeners();
  }

  /// 安装并重启：真正的替换由一个小脚本在本程序退出后完成喵～
  /// 返回 true 表示脚本已启动，调用方应立刻退出程序喵～
  Future<bool> install() async {
    final pkg = _downloaded;
    if (pkg == null) return false;
    stage = UpdateStage.installing;
    notifyListeners();
    try {
      if (Platform.isWindows) {
        await _installWindows(pkg);
      } else if (Platform.isMacOS) {
        await _installMac(pkg);
      } else {
        await _installLinux(pkg);
      }
      return true;
    } catch (e) {
      stage = UpdateStage.failed;
      stageError = '安装失败：$e';
      notifyListeners();
      return false;
    }
  }

  Future<void> _installWindows(String pkg) async {
    final exe = Platform.resolvedExecutable;
    final dir = File(exe).parent.path;
    final ps = File(p.join(p.dirname(pkg), 'update.ps1'));
    final q = _psQuote;
    final body = pkg.endsWith('.exe')
        // 安装版：静默运行安装包（装在用户目录，不需要管理员权限），装完再打开喵～
        ? "Start-Process -FilePath ${q(pkg)} -ArgumentList '/SILENT','/SUPPRESSMSGBOXES','/NORESTART' -Wait\n"
        // 免安装版：解压到临时目录，再覆盖到程序所在目录喵～
        : "\$tmp = Join-Path ${q(p.dirname(pkg))} 'unpacked'\n"
            "Expand-Archive -LiteralPath ${q(pkg)} -DestinationPath \$tmp -Force\n"
            "if (-not (Test-Path (Join-Path \$tmp 'xhti_fetch.exe'))) {\n"
            "  \$sub = Get-ChildItem \$tmp | Where-Object { \$_.PSIsContainer } | Select-Object -First 1\n"
            "  if (\$sub) { \$tmp = \$sub.FullName }\n"
            "}\n"
            "Copy-Item -Path (Join-Path \$tmp '*') -Destination ${q(dir)} -Recurse -Force\n";
    await ps.writeAsString(
      "\$ErrorActionPreference = 'Stop'\n"
      "try { Wait-Process -Id $pid -Timeout 60 } catch {}\n"
      '$body'
      'Start-Process -FilePath ${q(exe)}\n',
    );
    await Process.start(
      'powershell',
      ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-File', ps.path],
      mode: ProcessStartMode.detached,
    );
  }

  Future<void> _installMac(String pkg) async {
    // 当前程序的 .app 路径：…/XHTI Fetch.app/Contents/MacOS/XHTI Fetch 往上三级喵～
    final app = p.dirname(p.dirname(p.dirname(Platform.resolvedExecutable)));
    if (!app.endsWith('.app')) throw '找不到程序位置';
    final parent = p.dirname(app);
    final probe = File(p.join(parent, '.xhti-fetch-write-test'));
    try {
      probe.writeAsStringSync('');
      probe.deleteSync();
    } catch (_) {
      throw '没有权限写入 $parent';
    }
    // 先挂载 dmg，把新程序拷到临时目录，确认完整后再交给脚本替换喵～
    final work = p.dirname(pkg);
    final mnt = p.join(work, 'mnt');
    final staged = p.join(work, 'new', 'XHTI Fetch.app');
    final a = await Process.run('hdiutil', ['attach', '-nobrowse', '-readonly', '-noautoopen', '-mountpoint', mnt, pkg]);
    if (a.exitCode != 0) throw '无法打开安装包';
    try {
      final src = Directory(mnt).listSync().whereType<Directory>().where((d) => d.path.endsWith('.app')).firstOrNull;
      if (src == null) throw '安装包中没有程序';
      final c = await Process.run('ditto', [src.path, staged]);
      if (c.exitCode != 0) throw '复制新程序失败';
    } finally {
      await Process.run('hdiutil', ['detach', mnt, '-quiet']);
    }
    await Process.run('xattr', ['-dr', 'com.apple.quarantine', staged]);
    final sh = File(p.join(work, 'update.sh'));
    final q = _shQuote;
    final old = '$app.old';
    // 等本程序退出 → 旧版挪开 → 放入新版（失败就挪回旧版）→ 打开喵～
    await sh.writeAsString(
      '#!/bin/sh\n'
      'while kill -0 $pid 2>/dev/null; do sleep 0.3; done\n'
      'rm -rf ${q(old)}\n'
      'if mv ${q(app)} ${q(old)} && ditto ${q(staged)} ${q(app)}; then rm -rf ${q(old)}; '
      'else rm -rf ${q(app)}; mv ${q(old)} ${q(app)}; fi\n'
      'open ${q(app)}\n',
    );
    await Process.start('/bin/sh', [sh.path], mode: ProcessStartMode.detached);
  }

  Future<void> _installLinux(String pkg) async {
    final exe = Platform.resolvedExecutable;
    final dir = File(exe).parent.path;
    final work = p.dirname(pkg);
    final out = p.join(work, 'unpacked');
    Directory(out).createSync(recursive: true);
    final x = await Process.run('tar', ['-xzf', pkg, '-C', out]);
    if (x.exitCode != 0) throw '解压失败';
    // 压缩包里可能多一层文件夹喵～
    var src = out;
    if (!File(p.join(out, p.basename(exe))).existsSync()) {
      final sub = Directory(out).listSync().whereType<Directory>().firstOrNull;
      if (sub != null) src = sub.path;
    }
    final sh = File(p.join(work, 'update.sh'));
    final q = _shQuote;
    await sh.writeAsString(
      '#!/bin/sh\n'
      'while kill -0 $pid 2>/dev/null; do sleep 0.3; done\n'
      'cp -a ${q(src)}/. ${q(dir)}/\n'
      'nohup ${q(exe)} >/dev/null 2>&1 &\n',
    );
    await Process.start('/bin/sh', [sh.path], mode: ProcessStartMode.detached);
  }

  static String _shQuote(String s) => "'${s.replaceAll("'", "'\\''")}'";
  static String _psQuote(String s) => "'${s.replaceAll("'", "''")}'";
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
