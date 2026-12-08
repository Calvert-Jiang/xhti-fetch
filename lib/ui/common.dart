import 'dart:io';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/theme.dart';

/// 小下拉框。
class Select<T> extends StatelessWidget {
  const Select({
    super.key,
    required this.value,
    required this.items,
    required this.onChanged,
    this.label,
    this.width = 170,
  });

  final T value;
  final Map<T, String> items;
  final ValueChanged<T> onChanged;
  final String? label;
  final double width;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: width,
        child: DropdownButtonFormField<T>(
          initialValue: items.containsKey(value) ? value : items.keys.first,
          isExpanded: true,
          dropdownColor: XColors.panelAlt,
          borderRadius: BorderRadius.circular(8),
          decoration: InputDecoration(labelText: label),
          style: const TextStyle(fontSize: 13, color: XColors.text),
          items: [
            for (final e in items.entries)
              DropdownMenuItem(value: e.key, child: Text(e.value, overflow: TextOverflow.ellipsis)),
          ],
          onChanged: (v) {
            if (v != null) onChanged(v);
          },
        ),
      );
}

/// 看起来像一段文字的小菜单（「最佳画质 ▾」），比下拉框安静喵～
class TextMenu<T> extends StatelessWidget {
  const TextMenu({super.key, required this.value, required this.items, required this.onChanged, this.icon});

  final T value;
  final Map<T, String> items;
  final ValueChanged<T> onChanged;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final label = items[value] ?? items.values.first;
    return PopupMenuButton<T>(
      tooltip: '',
      position: PopupMenuPosition.under,
      onSelected: onChanged,
      itemBuilder: (_) => [
        for (final e in items.entries)
          PopupMenuItem(
            value: e.key,
            height: 36,
            child: Row(children: [
              SizedBox(
                width: 22,
                child: e.key == value ? const Icon(Icons.check_rounded, size: 16, color: XColors.navy) : null,
              ),
              Text(e.value),
            ]),
          ),
      ],
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (icon != null) ...[Icon(icon, size: 16, color: XColors.textMuted), const SizedBox(width: 6)],
          Text(label, style: const TextStyle(fontSize: 12.5, color: XColors.textMuted)),
          const Icon(Icons.expand_more_rounded, size: 16, color: XColors.dim),
        ]),
      ),
    );
  }
}

/// 可以多选的文字菜单：点一项勾上或取消，菜单不关喵～
class CheckMenu extends StatelessWidget {
  const CheckMenu({
    super.key,
    required this.items,
    required this.onChanged,
    required this.emptyLabel,
    this.icon,
  });

  /// 名字 → 是否勾选喵～
  final Map<String, bool> items;
  final void Function(String name, bool value) onChanged;
  final String emptyLabel;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final on = [for (final e in items.entries) if (e.value) e.key];
    return MenuAnchor(
      alignmentOffset: const Offset(0, 4),
      menuChildren: [
        for (final e in items.entries)
          CheckboxMenuButton(
            value: e.value,
            closeOnActivate: false,
            onChanged: (v) => onChanged(e.key, v ?? false),
            child: Padding(padding: const EdgeInsets.only(right: 12), child: Text(e.key)),
          ),
      ],
      builder: (context, c, _) => InkWell(
        borderRadius: BorderRadius.circular(6),
        onTap: () => c.isOpen ? c.close() : c.open(),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            if (icon != null) ...[Icon(icon, size: 16, color: XColors.textMuted), const SizedBox(width: 6)],
            Text(on.isEmpty ? emptyLabel : on.join('、'),
                style: const TextStyle(fontSize: 12.5, color: XColors.textMuted)),
            const Icon(Icons.expand_more_rounded, size: 16, color: XColors.dim),
          ]),
        ),
      ),
    );
  }
}

/// 路径太长时只显示最后两级喵～
String shortPath(String path) {
  final parts = path.split(RegExp(r'[\\/]')).where((s) => s.isNotEmpty).toList();
  return parts.length <= 2 ? path : '…/${parts.sublist(parts.length - 2).join('/')}';
}

class StatusChip extends StatelessWidget {
  const StatusChip(this.text, this.color, {super.key});
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: color.withValues(alpha: .12),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: color.withValues(alpha: .35)),
        ),
        child: Text(text, style: TextStyle(fontSize: 11.5, color: color, fontWeight: FontWeight.w500)),
      );
}

Future<void> openFolder(String path) async {
  if (!Directory(path).existsSync()) Directory(path).createSync(recursive: true);
  await launchUrl(Uri.file(path));
}

/// 在文件管理器里选中这个文件。
Future<void> revealFile(String path) async {
  if (!File(path).existsSync()) {
    await openFolder(File(path).parent.path);
    return;
  }
  if (Platform.isWindows) {
    await Process.run('explorer', ['/select,', path]);
  } else if (Platform.isMacOS) {
    await Process.run('open', ['-R', path]);
  } else {
    await openFolder(File(path).parent.path);
  }
}

Future<bool> confirm(BuildContext context, String title, String body, {String ok = '确定'}) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title, style: const TextStyle(fontSize: 17)),
      content: Text(body, style: const TextStyle(color: XColors.textMuted)),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('取消')),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(ok)),
      ],
    ),
  );
  return r ?? false;
}

/// 只认更新说明和用户协议里用到的几种写法：### 小标题、- 列表、普通段落喵～
class SimpleMarkdown extends StatelessWidget {
  const SimpleMarkdown(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) {
    final out = <Widget>[];
    for (final raw in text.split('\n')) {
      final line = raw.trimRight();
      if (line.trim().isEmpty) continue;
      if (line.startsWith('#')) {
        out.add(Padding(
          padding: EdgeInsets.only(top: out.isEmpty ? 0 : 12, bottom: 4),
          child: Text(line.replaceFirst(RegExp(r'^#+\s*'), ''),
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: XColors.text)),
        ));
      } else if (RegExp(r'^\s*[-*]\s').hasMatch(line)) {
        out.add(Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Padding(
              padding: EdgeInsets.only(top: 7, right: 10, left: 2),
              child: SizedBox(width: 4, height: 4, child: DecoratedBox(decoration: BoxDecoration(color: XColors.goldDark, shape: BoxShape.circle))),
            ),
            Expanded(child: Text(line.replaceFirst(RegExp(r'^\s*[-*]\s+'), ''), style: _body)),
          ]),
        ));
      } else {
        out.add(Padding(padding: const EdgeInsets.only(bottom: 4), child: Text(line, style: _body)));
      }
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: out);
  }

  static const _body = TextStyle(fontSize: 13, height: 1.55, color: XColors.textMuted);
}
