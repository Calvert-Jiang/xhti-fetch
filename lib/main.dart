import 'dart:async';
import 'dart:io';
import 'dart:ui' show AppExitResponse, FontFeature;

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:window_manager/window_manager.dart';

import 'app_state.dart';
import 'core/bridge.dart';
import 'core/paths.dart';
import 'core/theme.dart';
import 'ui/agreement_dialog.dart';
import 'ui/browser_page.dart';
import 'ui/download_page.dart';
import 'ui/settings_page.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await windowManager.ensureInitialized();
  await AppPaths.init();
  await App.init();
  await initWebViewEnvironment();
  runApp(const FetchApp());
}

class FetchApp extends StatelessWidget {
  const FetchApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'XHTI Fetch',
        debugShowCheckedModeBanner: false,
        theme: buildTheme(),
        scaffoldMessengerKey: messengerKey,
        navigatorKey: navigatorKey,
        home: const Shell(),
      );
}

/// 不在页面里也能弹提示（浏览器插件发来任务时用）喵～
final messengerKey = GlobalKey<ScaffoldMessengerState>();
final navigatorKey = GlobalKey<NavigatorState>();

/// Linux 上没有可用的网页组件，不显示内置浏览器喵～
bool get hasBrowser => !Platform.isLinux;

/// macOS 标题栏是透明的，内容要给左上角的红绿灯留位置喵～
double get titleBarInset => Platform.isMacOS ? 28 : 0;

class Shell extends StatefulWidget {
  const Shell({super.key});

  /// 0 下载、1 浏览器、2 设置；别的页面也能切换喵～
  static final index = ValueNotifier<int>(0);

  /// 设置里的分页：0 常规、1 账号、2 规则、3 内核喵～
  static final settingsTab = ValueNotifier<int>(0);

  static void openSettings(int tab) {
    settingsTab.value = tab;
    index.value = 2;
  }

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  final _pages = const [DownloadPage(), BrowserPage(), SettingsPage()];
  StreamSubscription<String>? _bridgeSub;
  late final AppLifecycleListener _life;

  @override
  void initState() {
    super.initState();
    // 关窗口时把还在跑的下载进程一起结束，不然它们会留在后台占着电脑喵～
    _life = AppLifecycleListener(onExitRequested: () async {
      await App.queue.stopAll();
      return AppExitResponse.exit;
    });
    // 插件发来下载任务时切到下载页并提示喵～
    // 插件请求配对：弹窗显示配对码，插件里输对了弹窗自己关掉喵～
    App.bridge.pairing.addListener(_onPairing);
    // 第一次打开（或协议更新后）先确认用户协议喵～
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = navigatorKey.currentContext;
      if (ctx != null) ensureAgreement(ctx);
    });
    _bridgeSub = App.bridge.events.stream.listen((msg) {
      if (msg == '已添加') Shell.index.value = 0;
      messengerKey.currentState
        ?..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('浏览器插件：$msg'), duration: const Duration(seconds: 2)));
    });
  }

  bool _codeShown = false;

  Future<void> _onPairing() async {
    final req = App.bridge.pairing.value;
    final ctx = navigatorKey.currentContext;
    if (req == null) {
      if (_codeShown && ctx != null) Navigator.of(ctx).pop();
      return;
    }
    if (_codeShown || ctx == null) return; // 已经在显示了，新的码会自动刷新喵～
    // 程序可能在后台或最小化，先把窗口拿到最前面，不然看不到配对码喵～
    try {
      await windowManager.show();
      await windowManager.focus();
    } catch (_) {}
    if (!ctx.mounted) return;
    _codeShown = true;
    await showDialog<void>(
      context: ctx,
      barrierDismissible: false,
      builder: (c) => ValueListenableBuilder<PairRequest?>(
        valueListenable: App.bridge.pairing,
        builder: (c, r, _) {
          final code = r?.code ?? req.code;
          return AlertDialog(
            title: const Text('配对浏览器插件'),
            content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('请在 ${r?.browser ?? req.browser} 的 XHTI Fetch 插件中输入：',
                  style: const TextStyle(color: XColors.textMuted, fontSize: 14)),
              const SizedBox(height: 18),
              Center(
                child: SelectableText(
                  '${code.substring(0, 3)} ${code.substring(3)}',
                  style: const TextStyle(
                    fontSize: 38,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 6,
                    color: XColors.navy,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              const SizedBox(height: 6),
            ]),
            actions: [
              TextButton(onPressed: App.bridge.cancelPair, child: const Text('取消')),
            ],
          );
        },
      ),
    );
    _codeShown = false;
  }

  @override
  void dispose() {
    App.bridge.pairing.removeListener(_onPairing);
    _bridgeSub?.cancel();
    _life.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: ValueListenableBuilder<int>(
        valueListenable: Shell.index,
        builder: (context, i, _) => Row(
          children: [
            _Rail(current: i),
            Expanded(child: IndexedStack(index: i, children: _pages)),
          ],
        ),
      ),
    );
  }
}

/// 左侧细图标栏（只放三个入口，其它都收进设置）喵～
class _Rail extends StatelessWidget {
  const _Rail({required this.current});
  final int current;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 72,
      decoration: const BoxDecoration(
        color: XColors.bgDeep,
        border: Border(right: BorderSide(color: XColors.border)),
      ),
      child: Column(
        children: [
          SizedBox(height: titleBarInset + 18),
          Tooltip(
            message: 'XHTI Fetch · XHTI Tools 系列',
            child: ClipRRect(
              borderRadius: BorderRadius.circular(9),
              child: SvgPicture.asset('assets/brand/icon_gold.svg', width: 36, height: 36),
            ),
          ),
          const SizedBox(height: 26),
          _RailButton(icon: Icons.south_rounded, label: '下载', selected: current == 0, onTap: () => Shell.index.value = 0, badge: true),
          if (hasBrowser)
            _RailButton(icon: Icons.language_rounded, label: '浏览器', selected: current == 1, onTap: () => Shell.index.value = 1),
          const Spacer(),
          // 有新版本时设置图标上亮一个小点喵～
          ListenableBuilder(
            listenable: App.updater,
            builder: (context, _) => _RailButton(
              icon: Icons.tune_rounded,
              label: '设置',
              selected: current == 2,
              onTap: () => Shell.index.value = 2,
              dot: App.updater.hasUpdate,
            ),
          ),
          const SizedBox(height: 16),
        ],
      ),
    );
  }
}

class _RailButton extends StatelessWidget {
  const _RailButton({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
    this.badge = false,
    this.dot = false,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final bool badge;
  final bool dot;

  @override
  Widget build(BuildContext context) {
    Widget iconW = Icon(icon, size: 21, color: selected ? XColors.navy : XColors.textMuted);
    if (dot) iconW = Badge(smallSize: 7, backgroundColor: XColors.red, child: iconW);
    if (badge) {
      iconW = ListenableBuilder(
        listenable: App.queue,
        builder: (context, child) {
          final n = App.queue.activeCount;
          return Badge(
            isLabelVisible: n > 0,
            label: Text('$n'),
            backgroundColor: XColors.goldDark,
            textColor: XColors.navy,
            child: child,
          );
        },
        child: iconW,
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Tooltip(
        message: label,
        preferBelow: false,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(10),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            curve: Curves.easeOut,
            width: 48,
            height: 52,
            decoration: BoxDecoration(
              color: selected ? XColors.panel : Colors.transparent,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: selected ? XColors.border : Colors.transparent),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                iconW,
                const SizedBox(height: 3),
                Text(label,
                    style: TextStyle(
                        fontSize: 10.5,
                        color: selected ? XColors.navy : XColors.textMuted,
                        fontWeight: selected ? FontWeight.w600 : FontWeight.w400)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
