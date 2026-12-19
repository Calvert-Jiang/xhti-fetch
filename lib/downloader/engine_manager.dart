import 'dart:convert';
import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

import '../core/paths.dart';
import '../core/updater.dart';
import 'engines/engine.dart';
import 'engines/others.dart';
import 'engines/ytdlp.dart';

final allEngines = <Engine>[
  YtDlpEngine(),
  LuxEngine(),
  GalleryDlEngine(),
  M3u8Engine(),
  Aria2Engine(),
];

Engine? engineById(String id) {
  for (final e in allEngines) {
    if (e.id == id) return e;
  }
  return null;
}

class EngineStatus {
  String? path;
  String? version;
  bool managed = false; // 装在程序自己的 engines 目录里（可以一键更新）
  bool bundled = false; // 安装包自带的喵～
  bool busy = false;
  String? message;
  double? progress; // 下载中 0～1，其余时候为 null 喵～
  bool get installed => path != null;
}

/// 安装包自带内核的目录：Windows 在 exe 旁边，macOS 在 .app/Contents/Resources 里喵～
String get bundledEnginesDir {
  final exeDir = File(Platform.resolvedExecutable).parent.path;
  return Platform.isMacOS
      ? p.join(p.dirname(exeDir), 'Resources', 'engines')
      : p.join(exeDir, 'engines');
}

bool get _isMacArm => Platform.isMacOS && Platform.version.contains('arm64');
String _exe(String name) => Platform.isWindows ? '$name.exe' : name;

class EngineManager extends ChangeNotifier {
  final Map<String, EngineStatus> status = {
    for (final e in allEngines) e.id: EngineStatus(),
    'ffmpeg': EngineStatus(),
  };

  String? get ffmpegPath => status['ffmpeg']!.path;
  bool isInstalled(String id) => status[id]?.installed ?? false;
  String? pathOf(String id) => status[id]?.path;

  /// macOS 上从 Finder 打开的程序拿不到终端里的 PATH，所以把 Homebrew 的目录也找一遍。
  List<String> get _searchDirs {
    final env = Platform.environment['PATH'] ?? '';
    final dirs = env.split(Platform.isWindows ? ';' : ':').where((d) => d.isNotEmpty).toList();
    if (Platform.isLinux) {
      final home = Platform.environment['HOME'];
      dirs.addAll(['/usr/local/bin', '/usr/bin', if (home != null) p.join(home, '.local', 'bin')]);
    }
    if (Platform.isMacOS) {
      dirs.addAll(['/opt/homebrew/bin', '/usr/local/bin', '/usr/bin']);
      final home = Platform.environment['HOME'];
      if (home != null) dirs.add(p.join(home, '.local', 'bin'));
      // pip 装的命令（pip3 install gallery-dl）喵～
      for (final base in [
        if (home != null) p.join(home, 'Library', 'Python'),
        '/Library/Frameworks/Python.framework/Versions',
      ]) {
        final d = Directory(base);
        if (!d.existsSync()) continue;
        for (final v in d.listSync().whereType<Directory>()) {
          dirs.add(p.join(v.path, 'bin'));
        }
      }
    }
    return dirs;
  }

  /// 在某个目录里找 name 或 name/name 喵～
  static String? _inDir(String dir, String binaryName) {
    for (final f in [
      File(p.join(dir, _exe(binaryName))),
      File(p.join(dir, binaryName, _exe(binaryName))),
    ]) {
      if (f.existsSync()) return f.path;
    }
    return null;
  }

  /// 系统里装的（Homebrew、pip、PATH）喵～
  String? _locateSystem(String binaryName, List<String> altNames) {
    for (final dir in _searchDirs) {
      for (final n in [binaryName, ...altNames]) {
        final f = File(p.join(dir, _exe(n)));
        if (f.existsSync()) return f.path;
      }
    }
    return null;
  }

  Future<void>? _firstCheck;

  /// 第一次检测完成（任务开始前等它，界面不用等）喵～
  Future<void> get ready => _firstCheck ??= refresh();

  /// 上次查到的版本：文件没变就不再运行它喵～
  /// yt-dlp、gallery-dl 在 Windows 上每次运行都要先解压几十 MB、再被杀毒软件扫一遍，
  /// 每次打开程序都同时跑一遍会让电脑卡好一阵喵～
  Map<String, dynamic> _cache = {};
  File get _cacheFile => File(p.join(AppPaths.root.path, 'engines_cache.json'));

  bool _unquarantined = false;

  Future<void> refresh() async {
    // 从网上下的 dmg 里拷出来的程序带着「隔离」标记，自带的内核会被 macOS 拦住；第一次检测前去掉喵～
    if (Platform.isMacOS && !_unquarantined && Directory(bundledEnginesDir).existsSync()) {
      _unquarantined = true;
      try {
        await Process.run('xattr', ['-dr', 'com.apple.quarantine', bundledEnginesDir]);
      } catch (_) {}
    }
    if (_cache.isEmpty && _cacheFile.existsSync()) {
      try {
        _cache = Map<String, dynamic>.from(jsonDecode(await _cacheFile.readAsString()));
      } catch (_) {}
    }
    // 一个一个查，不同时开一堆进程喵～
    for (final e in allEngines) {
      await _check(e.id, e.binaryName, e.altNames, e.versionArgs);
    }
    await _check('ffmpeg', 'ffmpeg', const [], const ['-version']);
    try {
      await writeJsonAtomic(_cacheFile, jsonEncode(_cache));
    } catch (_) {}
    notifyListeners();
  }

  Future<void> _check(String id, String bin, List<String> alt, List<String> vArgs) async {
    final s = status[id]!;
    // 数据目录（用户点过「安装 / 更新」）和安装包自带的都在时，用版本新的那个；
    // 不然以前装过的旧版会一直挡住新安装包带的新版喵～
    final managed = _inDir(AppPaths.engines.path, bin);
    final bundled = _inDir(bundledEnginesDir, bin);
    String? path;
    String? version;
    if (managed != null && bundled != null) {
      final vm = await _versionOf(id, managed, vArgs);
      final vb = await _versionOf(id, bundled, vArgs);
      final useBundled = vm == null || (vb != null && compareVersions(vb, vm) > 0);
      path = useBundled ? bundled : managed;
      version = useBundled ? vb : vm;
    } else {
      path = managed ?? bundled ?? _locateSystem(bin, alt);
      if (path != null) version = await _versionOf(id, path, vArgs);
    }
    s.path = path;
    s.managed = path != null && p.isWithin(AppPaths.engines.path, path);
    s.bundled = path != null && p.isWithin(bundledEnginesDir, path);
    s.version = path == null ? null : (version ?? '无法运行');
  }

  /// 读版本号（按文件大小和修改时间缓存，不用每次都运行）；运行不了返回 null 喵～
  Future<String?> _versionOf(String id, String path, List<String> vArgs) async {
    final stat = File(path).statSync();
    final sig = '${stat.size}:${stat.modified.millisecondsSinceEpoch}';
    final hit = _cache[path];
    if (hit is Map && hit['sig'] == sig && hit['version'] is String) return hit['version'] as String;
    try {
      final r = await Process.run(path, vArgs,
              stdoutEncoding: const Utf8Codec(allowMalformed: true),
              stderrEncoding: const Utf8Codec(allowMalformed: true))
          .timeout(const Duration(seconds: 20));
      final v = _shortVersion(id, '${r.stdout}\n${r.stderr}'.trim());
      _cache[path] = {'sig': sig, 'version': v};
      return v;
    } catch (_) {
      _cache.remove(path);
      return null;
    }
  }

  String _shortVersion(String id, String out) {
    final first = out.split('\n').firstWhere((l) => l.trim().isNotEmpty, orElse: () => '');
    final m = RegExp(r'v?\d+(?:\.\d+)+(?:[-.][\w]+)?').firstMatch(first) ??
        RegExp(r'v?\d+(?:\.\d+)+').firstMatch(out);
    if (id == 'ffmpeg') {
      final f = RegExp(r'ffmpeg version (\S+)').firstMatch(out);
      if (f != null) return f.group(1)!.length > 24 ? f.group(1)!.substring(0, 24) : f.group(1)!;
    }
    return m?.group(0) ?? first.trim();
  }

  /// 是否能在当前系统一键安装。
  bool canInstall(String id) {
    if (id == 'ffmpeg') return Platform.isWindows;
    final r = engineById(id)?.release;
    if (r == null) return false;
    if (Platform.isWindows) return r.windowsAsset != null;
    if (Platform.isMacOS) return (_isMacArm ? r.macArmAsset : r.macX64Asset) != null;
    return false;
  }

  String installHint(String id) => switch (id) {
        'ffmpeg' => Platform.isMacOS
            ? '在终端运行：brew install ffmpeg'
            : Platform.isLinux
                ? '请使用系统软件包管理器安装 ffmpeg'
                : '',
        'aria2' => Platform.isMacOS
            ? '在终端运行：brew install aria2'
            : Platform.isLinux
                ? '请使用系统软件包管理器安装 aria2'
                : '',
        'gallerydl' => Platform.isWindows ? '' : '在终端运行：pip3 install -U gallery-dl',
        _ => '',
      };

  /// 找到发布页里适合本机的文件喵～
  /// 先用 GitHub 接口；接口限流（同一网络每小时 60 次，用代理时很容易用完）就改读网页喵～
  Future<_Asset> _findRelease(ReleaseSource src, RegExp assetRe) async {
    const ua = {'User-Agent': 'xhti-fetch'};
    final api = src.tag == null
        ? 'https://api.github.com/repos/${src.repo}/releases/latest'
        : 'https://api.github.com/repos/${src.repo}/releases/tags/${src.tag}';
    try {
      final rel = await http
          .get(Uri.parse(api), headers: {...ua, 'Accept': 'application/vnd.github+json'})
          .timeout(const Duration(seconds: 20));
      if (rel.statusCode == 200) {
        final json = jsonDecode(rel.body) as Map<String, dynamic>;
        for (final a in (json['assets'] as List).cast<Map<String, dynamic>>()) {
          if (assetRe.hasMatch(a['name'] as String)) {
            return _Asset(json['tag_name'] as String, a['name'] as String,
                a['browser_download_url'] as String, (a['size'] as num?)?.toInt() ?? 0);
          }
        }
        throw '发布页中没有适用于本机的文件';
      }
    } on String {
      rethrow;
    } catch (_) {}

    // 备用：latest 会跳转到 /releases/tag/<版本>，再读这个版本的文件列表网页喵～
    var tag = src.tag;
    if (tag == null) {
      final c = http.Client();
      try {
        final req = http.Request('GET', Uri.parse('https://github.com/${src.repo}/releases/latest'))
          ..followRedirects = false
          ..headers.addAll(ua);
        final r = await c.send(req).timeout(const Duration(seconds: 20));
        final loc = r.headers['location'] ?? '';
        tag = Uri.decodeComponent(loc.split('/releases/tag/').last);
        if (!loc.contains('/releases/tag/') || tag.isEmpty) throw '无法获取最新版本，请检查网络';
      } finally {
        c.close();
      }
    }
    final page = await http
        .get(Uri.parse('https://github.com/${src.repo}/releases/expanded_assets/$tag'), headers: ua)
        .timeout(const Duration(seconds: 30));
    if (page.statusCode != 200) throw 'GitHub 返回 ${page.statusCode}，请稍后重试';
    for (final m in RegExp(r'href="(/[^"]+/releases/download/[^"]+)"').allMatches(page.body)) {
      final path = m.group(1)!;
      final name = Uri.decodeComponent(path.split('/').last);
      if (assetRe.hasMatch(name)) return _Asset(tag, name, 'https://github.com$path', 0);
    }
    throw '发布页中没有适用于本机的文件';
  }

  /// 从 GitHub 官方发布页下载并安装（或更新）内核。
  Future<void> install(String id) async {
    final s = status[id]!;
    if (s.busy) return;
    s.busy = true;
    s.message = '正在查询最新版本…';
    s.progress = null;
    notifyListeners();
    try {
      final ReleaseSource src;
      final RegExp? assetRe;
      final String bin;
      if (id == 'ffmpeg') {
        src = ffmpegRelease;
        assetRe = ffmpegWindowsAsset;
        bin = 'ffmpeg';
      } else {
        final e = engineById(id)!;
        src = e.release!;
        assetRe = Platform.isWindows
            ? src.windowsAsset
            : (_isMacArm ? src.macArmAsset : src.macX64Asset);
        bin = e.binaryName;
      }
      if (assetRe == null) throw '当前系统没有官方安装包';

      final rel = await _findRelease(src, assetRe);
      final json = {'tag_name': rel.tag};
      final name = rel.name;
      final url = rel.url;
      var total = rel.size;

      final work = Directory(p.join(AppPaths.temp.path, 'install_$id'));
      if (work.existsSync()) work.deleteSync(recursive: true);
      work.createSync(recursive: true);
      final file = File(p.join(work.path, name));

      // 边下边显示进度
      final client = http.Client();
      try {
        final resp = await client.send(http.Request('GET', Uri.parse(url))
          ..headers['User-Agent'] = 'xhti-fetch');
        if (resp.statusCode != 200) throw '下载失败（${resp.statusCode}）';
        if (total <= 0) total = resp.contentLength ?? 0;
        final sink = file.openWrite();
        var got = 0;
        var lastPct = -1;
        var lastUi = DateTime.now();
        // 网速快时 1% 可能几十毫秒就跳一次，刷太快文字会糊成一团，所以最多每 200 毫秒刷一次喵～
        await for (final chunk in resp.stream) {
          sink.add(chunk);
          got += chunk.length;
          if (total > 0) {
            final pct = (got * 100 ~/ total).clamp(0, 100).toInt();
            final now = DateTime.now();
            if (pct != lastPct && (now.difference(lastUi).inMilliseconds >= 200 || pct == 100)) {
              lastPct = pct;
              lastUi = now;
              s.progress = (got / total).clamp(0.0, 1.0).toDouble();
              s.message = '正在下载 ${json['tag_name']} … $pct%';
              notifyListeners();
            }
          }
        }
        await sink.close();
      } finally {
        client.close();
      }

      s.progress = null;
      s.message = '正在安装…';
      notifyListeners();

      final exeName = _exe(bin);
      String? found;
      if (name.endsWith('.zip') || name.endsWith('.tar.gz') || name.endsWith('.tgz')) {
        final out = Directory(p.join(work.path, 'x'));
        await extractFileToDisk(file.path, out.path);
        found = out
            .listSync(recursive: true)
            .whereType<File>()
            .map((f) => f.path)
            .firstWhere((f) => p.basename(f).toLowerCase() == exeName.toLowerCase(),
                orElse: () => throw '压缩包中未找到 $exeName');
      } else {
        found = file.path; // 直接就是可执行文件
      }

      if (src.copyWholeDir) {
        // ffmpeg 共享库版：把 bin 目录整个拷到 engines/ffmpeg/
        final dest = Directory(p.join(AppPaths.engines.path, bin));
        if (dest.existsSync()) dest.deleteSync(recursive: true);
        dest.createSync(recursive: true);
        for (final f in File(found).parent.listSync().whereType<File>()) {
          f.copySync(p.join(dest.path, p.basename(f.path)));
        }
      } else {
        final dest = File(p.join(AppPaths.engines.path, exeName));
        if (dest.existsSync()) dest.deleteSync();
        File(found).copySync(dest.path);
        if (!Platform.isWindows) {
          await Process.run('chmod', ['+x', dest.path]);
          // 去掉「来自互联网」的隔离标记，否则 macOS 会拦着不让运行
          await Process.run('xattr', ['-d', 'com.apple.quarantine', dest.path]);
        }
      }
      work.deleteSync(recursive: true);

      // 装完先试运行一次：架构不对（比如 Intel Mac 装了 M 芯片版）就删掉喵～
      final installed = src.copyWholeDir
          ? p.join(AppPaths.engines.path, bin, exeName)
          : p.join(AppPaths.engines.path, exeName);
      final vArgs = id == 'ffmpeg' ? ['-version'] : engineById(id)!.versionArgs;
      try {
        final r = await Process.run(installed, vArgs).timeout(const Duration(seconds: 30));
        if (r.exitCode != 0) throw r.exitCode;
      } catch (_) {
        final f = File(installed);
        if (src.copyWholeDir) {
          f.parent.deleteSync(recursive: true);
        } else if (f.existsSync()) {
          f.deleteSync();
        }
        throw '下载的程序无法在本机运行（可能是处理器架构不匹配）';
      }
      s.message = '已安装 ${json['tag_name']}';
    } catch (e) {
      s.message = '安装失败：$e';
    } finally {
      s.progress = null;
      s.busy = false;
      await refresh();
    }
  }
}

class _Asset {
  _Asset(this.tag, this.name, this.url, this.size);
  final String tag;
  final String name;
  final String url;
  final int size;
}
