import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app_state.dart';
import '../core/paths.dart';
import '../core/settings.dart';
import '../core/theme.dart';
import '../core/updater.dart';
import '../main.dart';
import 'accounts_page.dart';
import 'agreement_dialog.dart';
import 'common.dart';
import 'update_dialog.dart';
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
    void set(VoidCallback f) {
      f();
      s.save();
    }

    Widget row(String title, String? sub, Widget trailing) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 14),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: const TextStyle(fontWeight: FontWeight.w500, fontSize: 14)),
                if (sub != null) ...[
                  const SizedBox(height: 4),
                  Text(sub, style: const TextStyle(fontSize: 12, color: XColors.textMuted, height: 1.5)),
                ],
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
                '文件名',
                null,
                TextMenu<String>(value: s.fileName, items: fileNameOptions, onChanged: (v) => set(() => s.fileName = v)),
              ),
              const Divider(),
              row(
                '视频格式',
                null,
                TextMenu<String>(value: s.container, items: containerOptions, onChanged: (v) => set(() => s.container = v)),
              ),
              const Divider(),
              row(
                '音频格式',
                null,
                TextMenu<String>(
                    value: s.audioFormat, items: audioFormatOptions, onChanged: (v) => set(() => s.audioFormat = v)),
              ),
              const Divider(),
              row(
                '音频编码',
                null,
                TextMenu<String>(
                    value: s.audioCodec, items: audioCodecOptions, onChanged: (v) => set(() => s.audioCodec = v)),
              ),
              const Divider(),
              row(
                '字幕语言',
                null,
                TextMenu<String>(value: s.subLangs, items: subLangOptions, onChanged: (v) => set(() => s.subLangs = v)),
              ),
              const Divider(),
              row('将字幕嵌入视频', null, Switch(value: s.embedSubs, onChanged: (v) => set(() => s.embedSubs = v))),
              const Divider(),
              row('将封面嵌入视频', null, Switch(value: s.embedCover, onChanged: (v) => set(() => s.embedCover = v))),
              const Divider(),
              row('跳过已下载的视频', null,
                  Switch(value: s.skipDownloaded, onChanged: (v) => set(() => s.skipDownloaded = v))),
              const Divider(),
              row(
                '同时下载任务数',
                null,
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
                '单任务线程数',
                null,
                TextMenu<int>(value: s.threads, items: threadOptions, onChanged: (v) => set(() => s.threads = v)),
              ),
              const Divider(),
              row(
                '限速',
                null,
                TextMenu<String>(value: s.rateLimit, items: rateOptions, onChanged: (v) => set(() => s.rateLimit = v)),
              ),
              const Divider(),
              row(
                '失败重试次数',
                null,
                TextMenu<int>(value: s.retries, items: retryOptions, onChanged: (v) => set(() => s.retries = v)),
              ),
              const Divider(),
              row(
                '代理',
                null,
                SizedBox(
                  width: 230,
                  child: TextField(
                    controller: _proxy,
                    style: const TextStyle(fontSize: 13),
                    decoration: const InputDecoration(hintText: 'http://127.0.0.1:7890'),
                    onChanged: (v) {
                      s.proxy = v.trim();
                      s.save();
                    },
                  ),
                ),
              ),
              const Divider(),
              ListenableBuilder(
                listenable: App.bridge,
                builder: (context, _) {
                  final b = App.bridge;
                  return Column(children: [
                    row(
                      '浏览器插件',
                      !b.running
                          ? '本机端口 47811～47813 均被占用，插件无法连接'
                          : b.clients.isEmpty
                              ? '尚未配对'
                              : null,
                      TextButton(
                        onPressed: () => launchUrl(Uri.parse(
                            'https://github.com/Calvert-Jiang/xhti-fetch#%E6%B5%8F%E8%A7%88%E5%99%A8%E6%8F%92%E4%BB%B6')),
                        child: const Text('安装方法'),
                      ),
                    ),
                    for (final c in b.clients)
                      Padding(
                        padding: const EdgeInsets.only(left: 16, bottom: 6),
                        child: Row(children: [
                          const Icon(Icons.link_rounded, size: 16, color: XColors.green),
                          const SizedBox(width: 8),
                          Text(c.browser, style: const TextStyle(fontSize: 13)),
                          const SizedBox(width: 10),
                          Text('${c.pairedAt.month} 月 ${c.pairedAt.day} 日配对',
                              style: const TextStyle(fontSize: 12, color: XColors.dim)),
                          const Spacer(),
                          TextButton(onPressed: () => b.unpair(c), child: const Text('取消配对')),
                        ]),
                      ),
                  ]);
                },
              ),
              const Divider(),
              ListenableBuilder(
                listenable: App.updater,
                builder: (context, _) {
                  final u = App.updater;
                  return row(
                    '版本',
                    u.hasUpdate
                        ? '$appVersion，有新版本'
                        : u.checking
                            ? '$appVersion，正在检查…'
                            : u.error ?? (u.latest != null ? '$appVersion，已是最新版本' : appVersion),
                    u.hasUpdate
                        ? FilledButton(
                            onPressed: () => showUpdateDialog(context),
                            child: Text('更新到 ${u.latest}'),
                          )
                        : OutlinedButton(
                            onPressed: u.checking ? null : u.check,
                            child: const Text('检查更新'),
                          ),
                  );
                },
              ),
              const SizedBox(height: 36),
              Text('关于', style: serif(17)),
              const SizedBox(height: 12),
              const Text(
                'XHTI Fetch $appVersion，星晖科创 XHTI Tools 系列。\n'
                '请仅下载您有权保存的内容；不支持受 DRM 保护的内容。\n'
                '所用内核均为开源软件，版权归原作者所有：yt-dlp、lux、gallery-dl、N_m3u8DL-RE、aria2、FFmpeg。',
                style: TextStyle(fontSize: 12.5, color: XColors.textMuted, height: 1.8),
              ),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () => openFolder(AppPaths.root.path),
                  icon: const Icon(Icons.folder_outlined, size: 16),
                  label: const Text('打开数据目录'),
                ),
              ),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () => showAgreement(context),
                  icon: const Icon(Icons.description_outlined, size: 16),
                  label: const Text('用户协议'),
                ),
              ),
            ]),
          ),
        ],
      ),
    );
  }
}
