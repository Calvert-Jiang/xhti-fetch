import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import '../app_state.dart';
import '../core/paths.dart';
import '../core/theme.dart';
import '../downloader/models.dart';
import '../main.dart';
import 'accounts_page.dart';
import 'common.dart';
import 'engines_page.dart';
import 'rules_page.dart';

/// 设置：常规 / 账号 / 规则 / 内核，都收在这里，主界面保持干净喵～
class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  static const _tabs = ['常规', '账号', '规则', '内核'];

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: Shell.settingsTab,
      builder: (context, tab, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(height: titleBarInset),
          Padding(
            padding: const EdgeInsets.fromLTRB(40, 26, 40, 0),
            child: Text('设置', style: serif(26)),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(32, 14, 40, 0),
            child: Row(children: [
              for (var i = 0; i < _tabs.length; i++)
                _Tab(label: _tabs[i], selected: i == tab, onTap: () => Shell.settingsTab.value = i),
            ]),
          ),
          const Divider(),
          const SizedBox(height: 18),
          Expanded(
            child: IndexedStack(
              index: tab,
              children: const [_General(), AccountsPage(), RulesPage(), EnginesPage()],
            ),
          ),
        ],
      ),
    );
  }
}

class _Tab extends StatelessWidget {
  const _Tab({required this.label, required this.selected, required this.onTap});
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        hoverColor: Colors.transparent,
        borderRadius: BorderRadius.circular(6),
        child: Container(
          padding: const EdgeInsets.fromLTRB(8, 8, 8, 10),
          margin: const EdgeInsets.only(right: 14),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(color: selected ? XColors.navy : Colors.transparent, width: 2),
            ),
          ),
          child: Text(label,
              style: TextStyle(
                fontSize: 13.5,
                color: selected ? XColors.text : XColors.textMuted,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
              )),
        ),
      );
}

class _General extends StatefulWidget {
  const _General();

  @override
  State<_General> createState() => _GeneralState();
}

class _GeneralState extends State<_General> {
  final _proxy = TextEditingController(text: App.settings.proxy);

  @override
  Widget build(BuildContext context) {
    final s = App.settings;
    Widget row(String title, String sub, Widget trailing) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 14),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: const TextStyle(fontWeight: FontWeight.w500, fontSize: 14)),
                const SizedBox(height: 4),
                Text(sub, style: const TextStyle(fontSize: 12, color: XColors.textMuted, height: 1.5)),
              ]),
            ),
            const SizedBox(width: 24),
            trailing,
          ]),
        );

    return ListenableBuilder(
      listenable: s,
      builder: (context, _) => ListView(
        padding: const EdgeInsets.fromLTRB(40, 0, 40, 32),
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              row(
                '保存位置',
                s.downloadDir,
                Row(mainAxisSize: MainAxisSize.min, children: [
                  TextButton(onPressed: () => openFolder(s.downloadDir), child: const Text('打开')),
                  const SizedBox(width: 6),
                  OutlinedButton(
                    onPressed: () async {
                      final d = await getDirectoryPath(initialDirectory: s.downloadDir);
                      if (d != null) {
                        s.downloadDir = d;
                        await s.save();
                      }
                    },
                    child: const Text('更改…'),
                  ),
                ]),
              ),
              const Divider(),
              row(
                '默认画质',
                '下载页默认选的画质，下载时也可以临时改',
                TextMenu<String>(
                  value: s.defaultQuality,
                  items: qualityOptions,
                  onChanged: (v) {
                    s.defaultQuality = v;
                    s.save();
                  },
                ),
              ),
              const Divider(),
              row(
                '同时下载',
                '同时进行的任务个数，网速一般的话选 2～3',
                TextMenu<int>(
                  value: s.concurrency,
                  items: {for (var i = 1; i <= 6; i++) i: '$i 个'},
                  onChanged: (v) {
                    s.concurrency = v;
                    s.save();
                  },
                ),
              ),
              const Divider(),
              row(
                '下载整个列表',
                '链接是播放列表、合集或多 P 视频时全部下载；关闭则只下当前这一个',
                Switch(
                  value: s.allowPlaylist,
                  onChanged: (v) {
                    s.allowPlaylist = v;
                    s.save();
                  },
                ),
              ),
              const Divider(),
              row(
                '代理',
                '访问国外网站时需要，例如 http://127.0.0.1:7890；留空就是不用代理',
                SizedBox(
                  width: 230,
                  child: TextField(
                    controller: _proxy,
                    style: const TextStyle(fontSize: 13),
                    decoration: const InputDecoration(hintText: '不使用'),
                    onChanged: (v) {
                      s.proxy = v.trim();
                      s.save();
                    },
                  ),
                ),
              ),
              const SizedBox(height: 36),
              Text('关于', style: serif(17)),
              const SizedBox(height: 12),
              const Text(
                'XHTI Fetch（星晖下载）0.1.0 · XHTI Tools 系列 · 星晖科创 XHTI 内部免费工具。\n\n'
                '请只下载你有权保存的内容，仅供个人学习和参考，不要重新上传或用于商业用途。'
                '本工具不会、也不能破解带 DRM 加密的内容（如会员正片）。\n\n'
                '用到的开源软件：yt-dlp（Unlicense）、lux（MIT）、gallery-dl（GPL-2.0）、'
                'N_m3u8DL-RE（MIT）、aria2（GPL-2.0）、FFmpeg（LGPL-2.1）。'
                '它们按需从各自的官方发布页下载，作为独立程序调用，版权归原作者。',
                style: TextStyle(fontSize: 12.5, color: XColors.textMuted, height: 1.8),
              ),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () => openFolder(AppPaths.root.path),
                  icon: const Icon(Icons.folder_outlined, size: 16),
                  label: const Text('打开程序数据目录（账号、规则、任务记录都在这里）'),
                ),
              ),
            ]),
          ),
        ],
      ),
    );
  }
}
