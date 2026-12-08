import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../core/theme.dart';
import 'common.dart';

/// 协议有重要变化时把这个数加一，所有人会再确认一次喵～
const agreementVersion = 1;

Future<String> _loadAgreement() async {
  final text = await rootBundle.loadString('assets/agreement.md');
  // 第一行「# 标题」用作弹窗标题，正文里就不再重复喵～
  return text.split('\n').where((l) => !l.startsWith('# ')).join('\n').trim();
}

/// 还没同意过当前版本的协议时弹出来；不同意就退出程序喵～
Future<void> ensureAgreement(BuildContext context) async {
  if (App.settings.agreedVersion >= agreementVersion) return;
  final ok = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const _AgreementDialog(firstRun: true),
  );
  if (ok == true) {
    App.settings.agreedVersion = agreementVersion;
    await App.settings.save();
  } else {
    await App.queue.stopAll();
    exit(0);
  }
}

/// 设置里随时查看协议喵～
Future<void> showAgreement(BuildContext context) =>
    showDialog(context: context, builder: (_) => const _AgreementDialog(firstRun: false));

class _AgreementDialog extends StatelessWidget {
  const _AgreementDialog({required this.firstRun});
  final bool firstRun;

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: !firstRun,
        child: Dialog(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560, maxHeight: 620),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(30, 28, 24, 18),
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text('XHTI Fetch 用户协议', style: serif(21)),
                const SizedBox(height: 16),
                Flexible(
                  child: FutureBuilder<String>(
                    future: _loadAgreement(),
                    builder: (context, snap) => snap.hasData
                        ? Scrollbar(
                            thumbVisibility: true,
                            child: SingleChildScrollView(
                              padding: const EdgeInsets.only(right: 14),
                              child: SimpleMarkdown(snap.data!),
                            ),
                          )
                        : const SizedBox(height: 120),
                  ),
                ),
                const SizedBox(height: 20),
                Row(children: [
                  const Spacer(),
                  if (firstRun) ...[
                    TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('不同意')),
                    const SizedBox(width: 8),
                    FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('阅读并同意')),
                  ] else
                    FilledButton(onPressed: () => Navigator.pop(context), child: const Text('关闭')),
                ]),
              ]),
            ),
          ),
        ),
      );
}
