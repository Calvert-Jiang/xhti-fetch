import 'dart:io';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app_state.dart';
import '../core/theme.dart';
import '../core/updater.dart';
import 'common.dart';

/// 新版本窗口：版本号、更新内容、下载进度，下完重启安装喵～
Future<void> showUpdateDialog(BuildContext context) =>
    showDialog(context: context, barrierDismissible: false, builder: (_) => const _UpdateDialog());

class _UpdateDialog extends StatelessWidget {
  const _UpdateDialog();

  Future<void> _install(BuildContext context) async {
    final u = App.updater;
    if (!await u.install()) return;
    await App.queue.stopAll();
    exit(0);
  }

  @override
  Widget build(BuildContext context) {
    final u = App.updater;
    return ListenableBuilder(
      listenable: u,
      builder: (context, _) => Dialog(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480, maxHeight: 560),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(28, 26, 24, 18),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('XHTI Fetch ${u.latest}', style: serif(21)),
              const SizedBox(height: 4),
              Text('当前版本 $appVersion', style: const TextStyle(fontSize: 12.5, color: XColors.dim)),
              if (u.notes != null) ...[
                const SizedBox(height: 18),
                Flexible(child: SingleChildScrollView(child: SimpleMarkdown(u.notes!))),
              ],
              const SizedBox(height: 20),
              _footer(context, u),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _footer(BuildContext context, Updater u) {
    final close = TextButton(
      onPressed: u.stage == UpdateStage.installing
          ? null
          : () {
              if (u.stage == UpdateStage.downloading) u.cancelDownload();
              Navigator.pop(context);
            },
      child: Text(u.stage == UpdateStage.downloading ? '取消' : '稍后'),
    );
    switch (u.stage) {
      case UpdateStage.downloading:
        final pct = u.progress >= 0 ? '${(u.progress * 100).toStringAsFixed(0)}%' : '';
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: LinearProgressIndicator(
              value: u.progress >= 0 ? u.progress : null,
              minHeight: 5,
              backgroundColor: XColors.goldSoft,
              color: XColors.goldDark,
            ),
          ),
          const SizedBox(height: 10),
          Row(children: [
            Text('正在下载 $pct${u.speed.isEmpty ? '' : '  ·  ${u.speed}'}',
                style: const TextStyle(fontSize: 12.5, color: XColors.textMuted, fontFeatures: [FontFeature.tabularFigures()])),
            const Spacer(),
            close,
          ]),
        ]);
      case UpdateStage.ready:
      case UpdateStage.installing:
        return Row(children: [
          const Spacer(),
          close,
          const SizedBox(width: 8),
          FilledButton(
            onPressed: u.stage == UpdateStage.installing ? null : () => _install(context),
            child: Text(u.stage == UpdateStage.installing ? '正在安装…' : '重启并安装'),
          ),
        ]);
      case UpdateStage.failed:
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(u.stageError ?? '更新失败', style: const TextStyle(fontSize: 12.5, color: XColors.red)),
          const SizedBox(height: 10),
          Row(children: [
            TextButton(
              onPressed: () => launchUrl(Uri.parse(u.releasePage)),
              child: const Text('手动下载'),
            ),
            const Spacer(),
            close,
            const SizedBox(width: 8),
            FilledButton(onPressed: () => u.download(aria2: App.engines.pathOf('aria2')), child: const Text('重试')),
          ]),
        ]);
      case UpdateStage.idle:
        return Row(children: [
          const Spacer(),
          close,
          const SizedBox(width: 8),
          FilledButton(onPressed: () => u.download(aria2: App.engines.pathOf('aria2')), child: const Text('下载并安装')),
        ]);
    }
  }
}
