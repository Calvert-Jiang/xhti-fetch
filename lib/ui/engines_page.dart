import 'package:flutter/material.dart';

import '../app_state.dart';
import '../core/paths.dart';
import '../core/theme.dart';
import '../downloader/engine_manager.dart';
import 'common.dart';

class EnginesPage extends StatelessWidget {
  const EnginesPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionBar(
          subtitle: '',
          trailing: Wrap(spacing: 8, children: [
            OutlinedButton.icon(
              onPressed: () => openFolder(AppPaths.engines.path),
              icon: const Icon(Icons.folder_open_rounded, size: 16),
              label: const Text('内核目录'),
            ),
            OutlinedButton.icon(
              onPressed: () => App.engines.refresh(),
              icon: const Icon(Icons.refresh_rounded, size: 17),
              label: const Text('重新检测'),
            ),
            FilledButton.icon(
              onPressed: () async {
                for (final id in [...allEngines.map((e) => e.id), 'ffmpeg']) {
                  if (App.engines.canInstall(id)) await App.engines.install(id);
                }
              },
              icon: const Icon(Icons.system_update_alt_rounded, size: 17),
              label: const Text('全部安装 / 更新'),
            ),
          ]),
        ),
        Expanded(
          child: ListenableBuilder(
            listenable: App.engines,
            builder: (context, _) => ListView(
              padding: const EdgeInsets.fromLTRB(40, 0, 40, 32),
              children: [
                for (final e in allEngines)
                  _EngineTile(id: e.id, name: e.name, desc: e.description, homepage: e.homepage),
                _EngineTile(
                  id: 'ffmpeg',
                  name: 'ffmpeg',
                  desc: '用于合并音视频与转换格式（下载 B站等网站视频时必需）',
                  homepage: 'https://ffmpeg.org',
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _EngineTile extends StatelessWidget {
  const _EngineTile({required this.id, required this.name, required this.desc, required this.homepage});
  final String id;
  final String name;
  final String desc;
  final String homepage;

  @override
  Widget build(BuildContext context) {
    final s = App.engines.status[id]!;
    final m = App.engines;
    final hint = m.installHint(id);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Panel(
        padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
        child: Row(children: [
          Icon(s.installed ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
              color: s.installed ? XColors.green : XColors.dim, size: 22),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Text(name, style: const TextStyle(fontWeight: FontWeight.w600)),
                const SizedBox(width: 8),
                if (s.version != null) StatusChip(s.version!, XColors.textMuted),
                if (s.bundled) ...[
                  const SizedBox(width: 6),
                  const StatusChip('内置', XColors.green),
                ] else if (s.installed && !s.managed) ...[
                  const SizedBox(width: 6),
                  const StatusChip('系统', XColors.blue),
                ],
              ]),
              const SizedBox(height: 3),
              Text(desc, style: const TextStyle(fontSize: 12.5, color: XColors.textMuted)),
              if (s.path != null)
                Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: Text(s.path!, style: const TextStyle(fontSize: 11, color: XColors.dim)),
                ),
              if (s.message != null)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(s.message!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 12,
                            color: s.message!.contains('失败') ? XColors.red : XColors.gold,
                            fontFeatures: const [FontFeature.tabularFigures()])),
                    if (s.progress != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 6, right: 24),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(2),
                          child: LinearProgressIndicator(
                            value: s.progress,
                            minHeight: 3,
                            backgroundColor: XColors.goldSoft,
                            color: XColors.goldDark,
                          ),
                        ),
                      ),
                  ]),
                ),
              if (!s.installed && !m.canInstall(id) && hint.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: SelectableText(hint, style: const TextStyle(fontSize: 12, color: XColors.gold)),
                ),
            ]),
          ),
          if (s.busy)
            const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))
          else if (m.canInstall(id))
            OutlinedButton(
              onPressed: () => m.install(id),
              child: Text(s.installed && (s.managed || s.bundled) ? '更新' : '安装'),
            ),
        ]),
      ),
    );
  }
}
