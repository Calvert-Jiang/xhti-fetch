import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../core/settings.dart';
import '../core/theme.dart';
import '../downloader/models.dart';
import '../main.dart';
import 'common.dart';

enum _Filter { all, active, done }

class DownloadPage extends StatefulWidget {
  const DownloadPage({super.key});

  @override
  State<DownloadPage> createState() => _DownloadPageState();
}

class _DownloadPageState extends State<DownloadPage> {
  final _input = TextEditingController();
  final _items = TextEditingController(); // 整个列表时下哪几集喵～
  final _focus = FocusNode();
  String _account = 'auto';
  _Filter _filter = _Filter.all;

  /// 剪贴板里发现的链接（像 Downie 一样，回到窗口时提示一下）喵～
  String? _clipUrl;
  final Set<String> _ignoredClips = {};
  late final AppLifecycleListener _life;

  @override
  void initState() {
    super.initState();
    _life = AppLifecycleListener(onResume: _checkClipboard);
    _checkClipboard();
  }

  @override
  void dispose() {
    _life.dispose();
    super.dispose();
  }

  Future<void> _checkClipboard() async {
    final d = await Clipboard.getData('text/plain');
    final m = RegExp(r'https?://[^\s"<>]+').firstMatch(d?.text ?? '');
    final url = m?.group(0);
    final known = url == null ||
        _ignoredClips.contains(url) ||
        _input.text.contains(url) ||
        App.queue.tasks.any((t) => t.url == url);
    if (mounted) setState(() => _clipUrl = known ? null : url);
  }

  void _start([String? text]) {
    final src = (text ?? _input.text).trim();
    if (src.isEmpty) {
      _focus.requestFocus();
      return;
    }
    final added = App.queue.addFromText(
      src,
      playlistItems: App.settings.allowPlaylist ? _items.text : '',
      accountId: _account == 'auto' ? null : _account,
    );
    if (added.isEmpty) {
      toast(context, '没有找到链接，链接要以 http:// 或 https:// 开头');
      return;
    }
    if (text == null) _input.clear();
    setState(() {
      if (_clipUrl != null && src.contains(_clipUrl!)) _ignoredClips.add(_clipUrl!);
      _clipUrl = null;
      _filter = _Filter.all;
    });
  }

  List<DownloadTask> _visible() {
    final all = App.queue.tasks;
    return switch (_filter) {
      _Filter.all => all,
      _Filter.active => all.where((t) => t.status.isActive || t.status == TaskStatus.queued || t.status == TaskStatus.failed).toList(),
      _Filter.done => all.where((t) => t.status == TaskStatus.done).toList(),
    };
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(height: titleBarInset),
        Padding(
          padding: const EdgeInsets.fromLTRB(40, 26, 40, 0),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text('下载', style: serif(26)),
              const Spacer(),
              ListenableBuilder(
                listenable: App.queue,
                builder: (context, _) => _FilterTabs(
                  value: _filter,
                  counts: {
                    _Filter.all: App.queue.tasks.length,
                    _Filter.active: App.queue.tasks.where((t) => t.status != TaskStatus.done && t.status != TaskStatus.canceled).length,
                    _Filter.done: App.queue.tasks.where((t) => t.status == TaskStatus.done).length,
                  },
                  onChanged: (f) => setState(() => _filter = f),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 40),
          child: _inputBar(),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(44, 10, 40, 0),
          child: _options(),
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
          child: _clipUrl == null
              ? const SizedBox(width: double.infinity)
              : Padding(padding: const EdgeInsets.fromLTRB(40, 14, 40, 0), child: _clipBanner()),
        ),
        const SizedBox(height: 18),
        const Divider(),
        Expanded(
          child: ListenableBuilder(
            listenable: App.queue,
            builder: (context, _) {
              final tasks = _visible();
              if (App.queue.tasks.isEmpty) return const _EmptyState();
              if (tasks.isEmpty) {
                return Center(
                  child: Text(_filter == _Filter.done ? '还没有下载完成的' : '没有进行中的任务',
                      style: const TextStyle(color: XColors.dim, fontSize: 13)),
                );
              }
              return ListView.separated(
                padding: const EdgeInsets.fromLTRB(28, 6, 28, 24),
                itemCount: tasks.length + 1,
                separatorBuilder: (_, i) =>
                    const Padding(padding: EdgeInsets.symmetric(horizontal: 12), child: Divider()),
                itemBuilder: (context, i) {
                  if (i == tasks.length) return _listFooter();
                  return TaskRow(task: tasks[i]);
                },
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _inputBar() {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 6, 6, 6),
      decoration: BoxDecoration(
        color: XColors.panel,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: XColors.border),
        boxShadow: const [BoxShadow(color: Color(0x0A000000), blurRadius: 12, offset: Offset(0, 3))],
      ),
      child: Row(
        children: [
          const Icon(Icons.link_rounded, color: XColors.dim, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: CallbackShortcuts(
              bindings: {
                const SingleActivator(LogicalKeyboardKey.enter): _start,
              },
              child: TextField(
                controller: _input,
                focusNode: _focus,
                minLines: 1,
                maxLines: 4,
                style: const TextStyle(fontSize: 14.5),
                decoration: const InputDecoration(
                  hintText: '粘贴链接，可以一次粘贴多个',
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  filled: false,
                  contentPadding: EdgeInsets.symmetric(vertical: 12),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          FilledButton(
            onPressed: _start,
            style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 15)),
            child: const Text('下载'),
          ),
        ],
      ),
    );
  }

  /// 画质、编码、列表、账号用安静的文字菜单，不占地方；选过的会记住喵～
  Widget _options() {
    final s = App.settings;
    void set(VoidCallback f) {
      f();
      s.save();
    }

    return ListenableBuilder(
      listenable: Listenable.merge([App.accounts, s]),
      builder: (context, _) => Wrap(
        spacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          TextMenu<String>(
            icon: Icons.high_quality_outlined,
            value: s.defaultQuality,
            items: qualityOptions,
            onChanged: (v) => set(() => s.defaultQuality = v),
          ),
          TextMenu<String>(
            icon: Icons.movie_outlined,
            value: s.codec,
            items: codecOptions,
            onChanged: (v) => set(() => s.codec = v),
          ),
          TextMenu<bool>(
            icon: Icons.playlist_play_rounded,
            value: s.allowPlaylist,
            items: const {false: '只下这一个', true: '整个列表'},
            onChanged: (v) => set(() => s.allowPlaylist = v),
          ),
          if (s.allowPlaylist)
            SizedBox(
              width: 116,
              height: 30,
              child: TextField(
                controller: _items,
                style: const TextStyle(fontSize: 12.5),
                decoration: const InputDecoration(
                  hintText: '全部集数',
                  isDense: true,
                  contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                ),
                inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9,\-: ]'))],
              ),
            ),
          CheckMenu(
            icon: Icons.closed_caption_outlined,
            emptyLabel: '不要字幕和封面',
            items: {'字幕': s.wantSubs, '弹幕': s.wantDanmaku, '封面': s.wantCover},
            onChanged: (name, v) => set(() {
              switch (name) {
                case '字幕':
                  s.wantSubs = v;
                case '弹幕':
                  s.wantDanmaku = v;
                case '封面':
                  s.wantCover = v;
              }
            }),
          ),
          TextMenu<String>(
            icon: Icons.key_outlined,
            value: _account,
            items: {
              'auto': '自动登录',
              'none': '不登录',
              for (final a in App.accounts.accounts) a.id: a.name,
            },
            onChanged: (v) => setState(() => _account = v),
          ),
          TextButton.icon(
            onPressed: () => openFolder(s.downloadDir),
            icon: const Icon(Icons.folder_outlined, size: 16),
            label: Text(shortPath(s.downloadDir), style: const TextStyle(fontSize: 12.5)),
          ),
        ],
      ),
    );
  }

  Widget _clipBanner() => Container(
        padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
        decoration: BoxDecoration(
          color: XColors.goldSoft,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(children: [
          const Icon(Icons.content_paste_rounded, size: 16, color: XColors.gold),
          const SizedBox(width: 10),
          const Text('剪贴板里有链接', style: TextStyle(fontSize: 13, color: XColors.gold, fontWeight: FontWeight.w600)),
          const SizedBox(width: 10),
          Expanded(
            child: Text(_clipUrl!,
                maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, color: XColors.textMuted)),
          ),
          TextButton(
            onPressed: () => setState(() {
              _ignoredClips.add(_clipUrl!);
              _clipUrl = null;
            }),
            child: const Text('忽略'),
          ),
          FilledButton(
            onPressed: () => _start(_clipUrl),
            style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10)),
            child: const Text('下载它'),
          ),
        ]),
      );

  Widget _listFooter() {
    final finished = App.queue.tasks.where((t) => t.status == TaskStatus.done || t.status == TaskStatus.canceled).length;
    if (finished == 0) return const SizedBox(height: 8);
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Center(
        child: TextButton(
          onPressed: App.queue.clearFinished,
          child: const Text('清除已完成', style: TextStyle(fontSize: 12, color: XColors.dim)),
        ),
      ),
    );
  }
}

class _FilterTabs extends StatelessWidget {
  const _FilterTabs({required this.value, required this.counts, required this.onChanged});
  final _Filter value;
  final Map<_Filter, int> counts;
  final ValueChanged<_Filter> onChanged;

  static const _labels = {_Filter.all: '全部', _Filter.active: '进行中', _Filter.done: '已完成'};

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(color: XColors.bgDeep, borderRadius: BorderRadius.circular(9)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        for (final f in _Filter.values)
          GestureDetector(
            onTap: () => onChanged(f),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: f == value ? XColors.panel : Colors.transparent,
                borderRadius: BorderRadius.circular(7),
                boxShadow: f == value
                    ? const [BoxShadow(color: Color(0x14000000), blurRadius: 3, offset: Offset(0, 1))]
                    : null,
              ),
              child: Text(
                counts[f]! > 0 ? '${_labels[f]} ${counts[f]}' : _labels[f]!,
                style: TextStyle(
                  fontSize: 12.5,
                  color: f == value ? XColors.text : XColors.textMuted,
                  fontWeight: f == value ? FontWeight.w600 : FontWeight.w400,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ),
      ]),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState();

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.only(bottom: 60),
          child: Text('把链接交给我。', style: serif(22, weight: FontWeight.w500, color: XColors.dim)),
        ),
      );
}

/// 用的是哪个内核：下载中、完成后都显示；换过内核时把试过的按顺序列出来喵～
class _EngineTag extends StatelessWidget {
  const _EngineTag({required this.task});
  final DownloadTask task;

  @override
  Widget build(BuildContext context) {
    final t = task;
    // attempts 形如「yt-dlp：失败（…）」，取冒号前的名字喵～
    final tried = [
      for (final a in t.attempts)
        if (!a.contains('未安装')) a.split('：').first,
    ];
    final current = t.engineUsed;
    final chain = [
      ...tried,
      if (current != null && (tried.isEmpty || tried.last != current) && t.status.isActive) current,
    ];
    if (chain.isEmpty) return const SizedBox.shrink();
    final failed = t.status == TaskStatus.failed;
    return Tooltip(
      message: t.attempts.isEmpty ? '下载内核' : t.attempts.join('\n'),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
        decoration: BoxDecoration(
          color: failed ? XColors.red.withValues(alpha: .08) : XColors.bgDeep,
          borderRadius: BorderRadius.circular(5),
          border: Border.all(color: failed ? XColors.red.withValues(alpha: .3) : XColors.border),
        ),
        child: Text(
          chain.join(' › '),
          style: TextStyle(
            fontSize: 11,
            height: 1.3,
            fontWeight: FontWeight.w600,
            color: failed ? XColors.red : XColors.navy,
          ),
        ),
      ),
    );
  }
}

/// 一个下载任务（一行，不加卡片边框）喵～
class TaskRow extends StatefulWidget {
  const TaskRow({super.key, required this.task});
  final DownloadTask task;

  @override
  State<TaskRow> createState() => _TaskRowState();
}

class _TaskRowState extends State<TaskRow> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final t = widget.task;
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onDoubleTap: t.status == TaskStatus.done
            ? () => t.outputFile != null ? revealFile(t.outputFile!) : openFolder(t.outputDir)
            : null,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          decoration: BoxDecoration(
            color: _hover ? const Color(0x08000000) : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(children: [
            _Thumb(task: t),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    Flexible(
                      child: Text(t.displayTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: XColors.text)),
                    ),
                    const SizedBox(width: 10),
                    _EngineTag(task: t),
                  ]),
                  const SizedBox(height: 5),
                  _meta(t),
                  if (t.status.isActive) ...[
                    const SizedBox(height: 8),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(2),
                      child: LinearProgressIndicator(
                        value: t.status == TaskStatus.merging || t.progress < 0 ? null : t.progress,
                        minHeight: 3,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 12),
            AnimatedOpacity(
              duration: const Duration(milliseconds: 120),
              opacity: _hover || t.status == TaskStatus.failed ? 1 : .0,
              child: Row(mainAxisSize: MainAxisSize.min, children: _actions(t)),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _meta(DownloadTask t) {
    const muted = TextStyle(fontSize: 12, color: XColors.textMuted, fontFeatures: [FontFeature.tabularFigures()]);
    switch (t.status) {
      case TaskStatus.failed:
        return Text(t.error ?? '下载失败',
            maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: XColors.red));
      case TaskStatus.done:
        return Row(children: [
          const Icon(Icons.check_rounded, size: 14, color: XColors.green),
          const SizedBox(width: 4),
          const Text('已完成', style: muted),
        ]);
      case TaskStatus.queued:
        return const Text('等待中', style: muted);
      case TaskStatus.canceled:
        return const Text('已取消', style: muted);
      case TaskStatus.merging:
        return const Text('正在合并音视频', style: muted);
      case TaskStatus.running:
        return Row(children: [
          SizedBox(
            width: 52,
            child: Text(t.progress >= 0 ? '${(t.progress * 100).toStringAsFixed(0)}%' : '准备中', style: muted),
          ),
          if (t.speed.isNotEmpty) SizedBox(width: 96, child: Text(t.speed, style: muted)),
          if (t.eta.isNotEmpty) Text('还剩 ${t.eta}', style: muted),
        ]);
    }
  }

  List<Widget> _actions(DownloadTask t) {
    Widget btn(IconData icon, String tip, VoidCallback onTap) => IconButton(
          tooltip: tip,
          visualDensity: VisualDensity.compact,
          iconSize: 18,
          onPressed: onTap,
          icon: Icon(icon),
        );
    return [
      if (t.status == TaskStatus.done)
        btn(Icons.folder_open_outlined, '在文件夹中显示',
            () => t.outputFile != null ? revealFile(t.outputFile!) : openFolder(t.outputDir)),
      if (t.status == TaskStatus.failed || t.status == TaskStatus.canceled)
        btn(Icons.refresh_rounded, '重试', () => App.queue.retry(t)),
      if (t.status.isActive || t.status == TaskStatus.queued)
        btn(Icons.pause_circle_outline_rounded, '停止', () => App.queue.cancel(t)),
      btn(Icons.receipt_long_outlined, '详细日志', () => showDialog(context: context, builder: (_) => LogDialog(task: t))),
      btn(Icons.close_rounded, '从列表移除', () => App.queue.remove(t)),
    ];
  }
}

class _Thumb extends StatelessWidget {
  const _Thumb({required this.task});
  final DownloadTask task;

  @override
  Widget build(BuildContext context) {
    final placeholder = Container(
      color: XColors.goldSoft,
      alignment: Alignment.center,
      child: Icon(
        task.quality == 'audio' ? Icons.music_note_rounded : Icons.play_arrow_rounded,
        color: XColors.goldDark,
        size: 24,
      ),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: SizedBox(
        width: 96,
        height: 54,
        child: task.thumbnail == null
            ? placeholder
            : Image.network(task.thumbnail!, fit: BoxFit.cover, errorBuilder: (_, _, _) => placeholder),
      ),
    );
  }
}

class LogDialog extends StatelessWidget {
  const LogDialog({super.key, required this.task});
  final DownloadTask task;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: App.queue,
      builder: (context, _) {
        final text = [
          '网址：${task.url}',
          if (task.outputFile != null) '文件：${task.outputFile}',
          if (task.attempts.isNotEmpty) '尝试过的内核：\n  ${task.attempts.join('\n  ')}',
          '',
          ...task.log,
        ].join('\n');
        return AlertDialog(
          title: Text(task.displayTitle, maxLines: 1, overflow: TextOverflow.ellipsis),
          content: SizedBox(
            width: 760,
            height: 440,
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: XColors.panelAlt,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: XColors.border),
              ),
              child: SingleChildScrollView(
                reverse: true,
                child: SelectableText(text,
                    style: const TextStyle(
                        fontFamily: 'Menlo',
                        fontFamilyFallback: ['Consolas', 'monospace'],
                        fontSize: 11.5,
                        height: 1.6,
                        color: XColors.text)),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () {
                Clipboard.setData(ClipboardData(text: text));
                toast(context, '日志已复制');
              },
              child: const Text('复制日志'),
            ),
            FilledButton(onPressed: () => Navigator.pop(context), child: const Text('关闭')),
          ],
        );
      },
    );
  }
}
