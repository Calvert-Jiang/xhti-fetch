import 'dart:async';

import 'core/bridge.dart';
import 'core/settings.dart';
import 'core/updater.dart';
import 'downloader/engine_manager.dart';
import 'downloader/queue.dart';
import 'downloader/stores.dart';

/// 全局状态。程序很小，直接用一个单例最简单。
class App {
  static final settings = AppSettings();
  static final engines = EngineManager();
  static final accounts = AccountStore();
  static final rules = RuleStore();
  static final queue = DownloadQueue(settings, engines, accounts, rules);
  static final bridge = Bridge(queue, accounts);
  static final updater = Updater();

  static Future<void> init() async {
    await settings.load();
    await Future.wait([accounts.load(), rules.load(), queue.load()]);
    unawaited(engines.ready); // 在后台检测内核，不挡住界面喵～
    await bridge.start(); // 给浏览器插件用的本机接口喵～
    // 打开几秒后悄悄查一次新版本，有的话设置图标上会出现小红点喵～
    Future.delayed(const Duration(seconds: 4), updater.check);
  }
}
