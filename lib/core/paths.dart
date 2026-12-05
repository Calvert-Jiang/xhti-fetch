import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// 程序自己的数据目录：内核、账号登录信息、任务列表、规则都放这里。
/// Windows: %APPDATA%\cn.com.xhti\xhti_fetch
/// macOS:   ~/Library/Application Support/cn.com.xhti.xhtiFetch
class AppPaths {
  static late Directory root;

  static Directory get engines => Directory(p.join(root.path, 'engines'));
  static Directory get accounts => Directory(p.join(root.path, 'accounts'));
  static Directory get temp => Directory(p.join(root.path, 'temp'));
  static File get tasksFile => File(p.join(root.path, 'tasks.json'));
  static File get rulesFile => File(p.join(root.path, 'rules.json'));
  static File get accountsFile => File(p.join(root.path, 'accounts.json'));
  static File get settingsFile => File(p.join(root.path, 'settings.json'));

  static Future<void> init() async {
    root = await getApplicationSupportDirectory();
    for (final d in [root, engines, accounts, temp]) {
      if (!d.existsSync()) d.createSync(recursive: true);
    }
  }

  /// 系统「下载」文件夹下的 XHTI 子目录，作为默认保存位置。
  static Future<String> defaultDownloadDir() async {
    Directory? dl;
    try {
      dl = await getDownloadsDirectory();
    } catch (_) {}
    final base = dl?.path ??
        p.join(Platform.environment['USERPROFILE'] ??
            Platform.environment['HOME'] ??
            root.path, 'Downloads');
    return p.join(base, 'XHTI');
  }
}

/// 读写 JSON 文件时先写临时文件再改名，避免写一半断电把文件弄坏。
Future<void> writeJsonAtomic(File f, String content) async {
  final tmp = File('${f.path}.tmp');
  await tmp.writeAsString(content, flush: true);
  if (f.existsSync()) await f.delete();
  await tmp.rename(f.path);
}
