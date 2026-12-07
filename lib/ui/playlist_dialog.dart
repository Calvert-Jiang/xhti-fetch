import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../core/theme.dart';
import '../downloader/playlist.dart';

/// 选集的结果：playlist 为 false 表示只是单个视频；items 为空表示全部喵～
class PlaylistPick {
  const PlaylistPick(this.playlist, this.items, {this.urls});
  final bool playlist;
  final String items;
  final List<String>? urls; // UP 主主页：每个选中的视频单独一个网址喵～
}

/// 读出合集后让用户勾选要下载的视频；取消时返回 null 喵～
Future<PlaylistPick?> pickPlaylist(BuildContext context, String url) =>
    showDialog<PlaylistPick>(context: context, builder: (_) => _PlaylistDialog(url: url));

class _PlaylistDialog extends StatefulWidget {
  const _PlaylistDialog({required this.url});
  final String url;

  @override
  State<_PlaylistDialog> createState() => _PlaylistDialogState();
}

class _PlaylistDialogState extends State<_PlaylistDialog> {
  List<ListEntry>? _entries;
  final Set<int> _picked = {};
  int? _anchor; // 按住 Shift 连选时的起点喵～
  int _loaded = 0, _total = 0; // UP 主视频多时显示读到哪了喵～

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final r = await readPlaylist(App.queue, widget.url, onProgress: (loaded, total) {
      if (mounted) {
        setState(() {
          _loaded = loaded;
          _total = total;
        });
      }
    });
    if (!mounted) return;
    if (r == null) {
      // 读不出列表时交给下载内核按整个合集处理喵～
      Navigator.pop(context, const PlaylistPick(true, ''));
    } else if (r.isEmpty) {
      Navigator.pop(context, const PlaylistPick(false, ''));
    } else {
      setState(() {
        _entries = r;
        _picked.addAll(r.map((e) => e.index));
      });
    }
  }

  void _toggle(int index) {
    final shift = HardwareKeyboard.instance.isShiftPressed;
    setState(() {
      if (shift && _anchor != null) {
        final on = _picked.contains(_anchor);
        final lo = _anchor! < index ? _anchor! : index, hi = _anchor! < index ? index : _anchor!;
        for (final e in _entries!) {
          if (e.index >= lo && e.index <= hi) on ? _picked.add(e.index) : _picked.remove(e.index);
        }
      } else {
        _picked.contains(index) ? _picked.remove(index) : _picked.add(index);
        _anchor = index;
      }
    });
  }

  void _submit() {
    final list = _entries!;
    if (list.first.url != null) {
      final urls = [for (final e in list) if (_picked.contains(e.index)) e.url!];
      Navigator.pop(context, PlaylistPick(false, '', urls: urls));
      return;
    }
    final all = _picked.length == list.length;
    Navigator.pop(context, PlaylistPick(true, all ? '' : compactItems(_picked.toList())));
  }

  @override
  Widget build(BuildContext context) {
    final list = _entries;
    return Dialog(
      insetPadding: const EdgeInsets.all(40),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560, maxHeight: 600),
        child: list == null ? _loading() : _picker(list),
      ),
    );
  }

  Widget _loading() => Padding(
        padding: const EdgeInsets.fromLTRB(28, 28, 20, 20),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
            const SizedBox(width: 14),
            Text(_total > 0 ? '正在读取视频列表 $_loaded / $_total' : '正在读取视频列表…',
                style: serif(16, weight: FontWeight.w500)),
          ]),
          const SizedBox(height: 16),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(onPressed: () => Navigator.pop(context), child: const Text('取消')),
          ),
        ]),
      );

  Widget _picker(List<ListEntry> list) {
    final allOn = _picked.length == list.length;
    final state = allOn ? true : (_picked.isEmpty ? false : null);
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(28, 24, 28, 4),
        child: Text('选择要下载的视频', style: serif(19)),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 28, 8),
        child: Row(children: [
          Checkbox(
            tristate: true,
            value: state,
            onChanged: (_) => setState(() {
              allOn ? _picked.clear() : _picked.addAll(list.map((e) => e.index));
              _anchor = null;
            }),
          ),
          Text(allOn ? '取消全选' : '全选', style: const TextStyle(fontSize: 13, color: XColors.textMuted)),
          const Spacer(),
          if (_total > list.length)
            Padding(
              padding: const EdgeInsets.only(right: 14),
              child: Text('已读取 ${list.length} / $_total',
                  style: const TextStyle(fontSize: 12.5, color: XColors.red, fontFeatures: [FontFeature.tabularFigures()])),
            ),
          Text('已选 ${_picked.length} / ${list.length}',
              style: const TextStyle(fontSize: 12.5, color: XColors.dim, fontFeatures: [FontFeature.tabularFigures()])),
        ]),
      ),
      const Divider(height: 1),
      Flexible(
        child: ListView.builder(
          padding: const EdgeInsets.symmetric(vertical: 4),
          itemCount: list.length,
          itemExtent: 40,
          itemBuilder: (_, i) => _row(list[i]),
        ),
      ),
      const Divider(height: 1),
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 14),
        child: Row(children: [
          const Spacer(),
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('取消')),
          const SizedBox(width: 8),
          FilledButton(
            onPressed: _picked.isEmpty ? null : _submit,
            child: Text('下载所选（${_picked.length}）'),
          ),
        ]),
      ),
    ]);
  }

  Widget _row(ListEntry e) {
    final on = _picked.contains(e.index);
    return InkWell(
      onTap: () => _toggle(e.index),
      child: Padding(
        padding: const EdgeInsets.only(left: 16, right: 28),
        child: Row(children: [
          Checkbox(value: on, onChanged: (_) => _toggle(e.index)),
          SizedBox(
            width: 40,
            child: Text('${e.index}',
                style: const TextStyle(fontSize: 12.5, color: XColors.dim, fontFeatures: [FontFeature.tabularFigures()])),
          ),
          Expanded(
            child: Text(e.title.isEmpty ? '第 ${e.index} 个视频' : e.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 13.5, color: on ? XColors.text : XColors.dim)),
          ),
          if (e.duration != null)
            Padding(
              padding: const EdgeInsets.only(left: 16),
              child: Text(_fmt(e.duration!),
                  style: const TextStyle(fontSize: 12.5, color: XColors.dim, fontFeatures: [FontFeature.tabularFigures()])),
            ),
        ]),
      ),
    );
  }

  static String _fmt(int s) {
    final h = s ~/ 3600, m = s % 3600 ~/ 60, sec = s % 60;
    String two(int v) => v.toString().padLeft(2, '0');
    return h > 0 ? '$h:${two(m)}:${two(sec)}' : '$m:${two(sec)}';
  }
}
