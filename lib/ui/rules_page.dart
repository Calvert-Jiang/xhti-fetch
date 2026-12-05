import 'package:flutter/material.dart';

import '../app_state.dart';
import '../core/theme.dart';
import '../downloader/engine_manager.dart';
import '../downloader/models.dart';
import '../downloader/router.dart';
import 'common.dart';

class RulesPage extends StatefulWidget {
  const RulesPage({super.key});

  @override
  State<RulesPage> createState() => _RulesPageState();
}

class _RulesPageState extends State<RulesPage> {
  final _test = TextEditingController();

  String _engineNames(List<String> ids) =>
      ids.map((e) => engineById(e)?.name ?? e).join(' → ');

  Future<void> _edit(SiteRule? rule) async {
    final r = rule ??
        SiteRule(id: newId(), name: '', pattern: '', engines: ['ytdlp']);
    final name = TextEditingController(text: r.name);
    final pattern = TextEditingController(text: r.pattern);
    final engines = List<String>.from(r.engines);
    var account = r.accountId ?? 'auto';
    final extra = {
      for (final e in allEngines) e.id: TextEditingController(text: r.extraArgs[e.id] ?? ''),
    };

    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, setD) => AlertDialog(
          title: Text(rule == null ? '新建规则' : '编辑规则', style: const TextStyle(fontSize: 17)),
          content: SizedBox(
            width: 560,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(controller: name, decoration: const InputDecoration(labelText: '规则名称')),
                  const SizedBox(height: 12),
                  TextField(
                    controller: pattern,
                    decoration: const InputDecoration(
                      labelText: '网址匹配',
                      hintText: '例如 *bilibili.com/video/*，* 表示任意文字；只写 douyin 也行',
                    ),
                  ),
                  const SizedBox(height: 16),
                  const Text('内核顺序（从上往下试，前一个失败就换下一个）',
                      style: TextStyle(color: XColors.textMuted, fontSize: 12.5)),
                  const SizedBox(height: 8),
                  Container(
                    decoration: BoxDecoration(
                      border: Border.all(color: XColors.border),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: ReorderableListView(
                      shrinkWrap: true,
                      buildDefaultDragHandles: false,
                      onReorderItem: (a, b) => setD(() {
                        engines.insert(b, engines.removeAt(a));
                      }),
                      children: [
                        for (var i = 0; i < engines.length; i++)
                          ListTile(
                            key: ValueKey(engines[i]),
                            dense: true,
                            leading: ReorderableDragStartListener(
                              index: i,
                              child: const Icon(Icons.drag_indicator_rounded, color: XColors.dim),
                            ),
                            title: Text('${i + 1}. ${engineById(engines[i])?.name ?? engines[i]}'),
                            trailing: IconButton(
                              iconSize: 18,
                              icon: const Icon(Icons.close_rounded),
                              onPressed: () => setD(() => engines.removeAt(i)),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(spacing: 6, runSpacing: 6, children: [
                    for (final e in allEngines.where((e) => !engines.contains(e.id)))
                      ActionChip(
                        avatar: const Icon(Icons.add, size: 16),
                        label: Text(e.name),
                        backgroundColor: XColors.panel,
                        side: const BorderSide(color: XColors.border),
                        onPressed: () => setD(() => engines.add(e.id)),
                      ),
                  ]),
                  const SizedBox(height: 16),
                  Select<String>(
                    label: '登录账号',
                    width: 560,
                    value: account,
                    items: {
                      'auto': '自动匹配（按域名）',
                      for (final a in App.accounts.accounts) a.id: '${a.name}（${a.domain}）',
                    },
                    onChanged: (v) => setD(() => account = v),
                  ),
                  const SizedBox(height: 16),
                  const Text('额外命令行参数（高级，可留空）',
                      style: TextStyle(color: XColors.textMuted, fontSize: 12.5)),
                  const SizedBox(height: 8),
                  for (final id in engines) ...[
                    TextField(
                      controller: extra[id],
                      style: const TextStyle(fontSize: 12.5),
                      decoration: InputDecoration(
                        labelText: engineById(id)?.name ?? id,
                        hintText: _argHint(id),
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('取消')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('保存')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    if (pattern.text.trim().isEmpty || engines.isEmpty) {
      if (mounted) toast(context, '网址匹配和内核都不能为空');
      return;
    }
    r
      ..name = name.text.trim().isEmpty ? pattern.text.trim() : name.text.trim()
      ..pattern = pattern.text.trim()
      ..engines = engines
      ..accountId = account == 'auto' ? null : account
      ..extraArgs = {
        for (final id in engines)
          if (extra[id]!.text.trim().isNotEmpty) id: extra[id]!.text.trim(),
      };
    if (rule == null) App.rules.rules.add(r);
    await App.rules.save();
  }

  String _argHint(String id) => switch (id) {
        'ytdlp' => '例如 --write-subs --sub-langs zh-Hans',
        'm3u8' => '例如 --thread-count 16',
        'aria2' => '例如 -x 16',
        'gallerydl' => '例如 --range 1-20',
        'lux' => '例如 -C（同时下字幕）',
        _ => '',
      };

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionBar(
          subtitle: '给特定网站指定内核顺序、账号和参数。从上往下匹配，第一条命中的生效',
          trailing: FilledButton.icon(
            onPressed: () => _edit(null),
            icon: const Icon(Icons.add_rounded, size: 18),
            label: const Text('新建规则'),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(40, 0, 40, 14),
          child: Panel(
            padding: const EdgeInsets.all(12),
            child: ListenableBuilder(
              listenable: Listenable.merge([_test, App.rules]),
              builder: (context, _) {
                final url = _test.text.trim();
                final rule = url.isEmpty ? null : App.rules.match(url);
                final plan = url.isEmpty ? null : planFor(DownloadTask(id: '', url: url, outputDir: ''), rule);
                return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  TextField(
                    controller: _test,
                    style: const TextStyle(fontSize: 13),
                    decoration: const InputDecoration(
                      hintText: '测试：粘贴一个网址，看看会用哪条规则、哪些内核',
                      prefixIcon: Icon(Icons.science_outlined, size: 18),
                    ),
                  ),
                  if (plan != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      '${rule == null ? '没有规则命中，使用默认顺序' : '命中规则「${rule.name}」'}：${_engineNames(plan.engines)}',
                      style: const TextStyle(fontSize: 12.5, color: XColors.gold),
                    ),
                  ],
                ]);
              },
            ),
          ),
        ),
        Expanded(
          child: ListenableBuilder(
            listenable: App.rules,
            builder: (context, _) {
              final list = App.rules.rules;
              return ReorderableListView.builder(
                padding: const EdgeInsets.fromLTRB(40, 0, 40, 32),
                buildDefaultDragHandles: false,
                itemCount: list.length,
                onReorderItem: (a, b) {
                  list.insert(b, list.removeAt(a));
                  App.rules.save();
                },
                itemBuilder: (context, i) {
                  final r = list[i];
                  return Padding(
                    key: ValueKey(r.id),
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Panel(
                      padding: const EdgeInsets.fromLTRB(8, 10, 8, 10),
                      child: Row(children: [
                        ReorderableDragStartListener(
                          index: i,
                          child: const Padding(
                            padding: EdgeInsets.all(6),
                            child: Icon(Icons.drag_indicator_rounded, color: XColors.dim),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(r.name,
                                style: TextStyle(
                                    fontWeight: FontWeight.w500,
                                    color: r.enabled ? XColors.text : XColors.dim)),
                            const SizedBox(height: 3),
                            Text(
                              '${r.pattern}  →  ${_engineNames(r.engines)}'
                              '${r.accountId != null ? '  · 账号：${App.accounts.byId(r.accountId)?.name ?? '已删除'}' : ''}',
                              style: const TextStyle(fontSize: 12, color: XColors.textMuted),
                            ),
                          ]),
                        ),
                        Switch(
                          value: r.enabled,
                          onChanged: (v) {
                            r.enabled = v;
                            App.rules.save();
                          },
                        ),
                        IconButton(
                          tooltip: '编辑',
                          iconSize: 18,
                          color: XColors.textMuted,
                          onPressed: () => _edit(r),
                          icon: const Icon(Icons.edit_outlined),
                        ),
                        IconButton(
                          tooltip: '删除',
                          iconSize: 18,
                          color: XColors.textMuted,
                          onPressed: () async {
                            if (await confirm(context, '删除规则', '删除规则「${r.name}」？', ok: '删除')) {
                              list.remove(r);
                              await App.rules.save();
                            }
                          },
                          icon: const Icon(Icons.delete_outline_rounded),
                        ),
                      ]),
                    ),
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }
}
