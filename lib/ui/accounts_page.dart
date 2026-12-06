import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import '../app_state.dart';
import '../core/theme.dart';
import '../downloader/models.dart';
import '../main.dart';
import 'common.dart';

/// 解析 Netscape 格式的 cookies.txt（浏览器扩展导出的那种）。
List<StoredCookie> parseNetscape(String text) {
  final out = <StoredCookie>[];
  for (var line in text.split(RegExp(r'\r?\n'))) {
    var httpOnly = false;
    if (line.startsWith('#HttpOnly_')) {
      httpOnly = true;
      line = line.substring(10);
    } else if (line.startsWith('#') || line.trim().isEmpty) {
      continue;
    }
    final f = line.split('\t');
    if (f.length < 7) continue;
    final exp = int.tryParse(f[4]) ?? 0;
    out.add(
      StoredCookie(
        domain: f[0],
        path: f[2],
        secure: f[3].toUpperCase() == 'TRUE',
        expires: exp == 0 ? null : exp,
        name: f[5],
        value: f.sublist(6).join('\t'),
        httpOnly: httpOnly,
      ),
    );
  }
  return out;
}

/// 解析「a=1; b=2」形式的 Cookie 文本。
List<StoredCookie> parseHeader(String text, String domain) {
  final d = domain.startsWith('.') ? domain : '.$domain';
  return text
      .replaceFirst(RegExp(r'^\s*cookie:\s*', caseSensitive: false), '')
      .split(';')
      .map((s) => s.trim())
      .where((s) => s.contains('='))
      .map((s) {
        final i = s.indexOf('=');
        return StoredCookie(name: s.substring(0, i).trim(), value: s.substring(i + 1).trim(), domain: d);
      })
      .toList();
}

class AccountsPage extends StatelessWidget {
  const AccountsPage({super.key});

  Future<void> _manual(BuildContext context, {SiteAccount? edit}) async {
    final name = TextEditingController(text: edit?.name ?? '');
    final domain = TextEditingController(text: edit?.domain ?? '');
    final cookie = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(edit == null ? '手动添加账号' : '编辑账号', style: const TextStyle(fontSize: 17)),
        content: SizedBox(
          width: 480,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: name,
                decoration: const InputDecoration(labelText: '账号名称'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: domain,
                decoration: const InputDecoration(labelText: '网站域名，例如 bilibili.com'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: cookie,
                minLines: 3,
                maxLines: 6,
                style: const TextStyle(fontSize: 12),
                decoration: InputDecoration(
                  labelText: edit == null ? 'Cookie' : 'Cookie（留空 = 不修改）',
                  hintText: '粘贴「name=value; name2=value2」格式的内容，或 cookies.txt 的全部内容',
                  alignLabelWithHint: true,
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('保存')),
        ],
      ),
    );
    if (ok != true) return;
    final d = domain.text.trim().replaceFirst(RegExp(r'^https?://'), '').split('/').first;
    if (d.isEmpty) {
      if (context.mounted) toast(context, '请填写网站域名');
      return;
    }
    final text = cookie.text.trim();
    var cookies = edit?.cookies ?? <StoredCookie>[];
    if (text.isNotEmpty) {
      cookies = text.contains('\t') ? parseNetscape(text) : parseHeader(text, d);
    }
    if (cookies.isEmpty) {
      if (context.mounted) toast(context, '未读取到有效的 Cookie');
      return;
    }
    await App.accounts.upsert(
      SiteAccount(
        id: edit?.id ?? newId(),
        name: name.text.trim().isEmpty ? d : name.text.trim(),
        domain: d,
        cookies: cookies,
      ),
    );
  }

  Future<void> _importFile(BuildContext context) async {
    final file = await openFile(
      acceptedTypeGroups: const [
        XTypeGroup(label: 'cookies.txt', extensions: ['txt']),
      ],
    );
    if (file == null) return;
    final cookies = parseNetscape(await file.readAsString());
    if (cookies.isEmpty) {
      if (context.mounted) toast(context, '该文件不是 Netscape 格式的 cookies.txt');
      return;
    }
    // 按主域名分组，每个网站一个账号
    final groups = <String, List<StoredCookie>>{};
    for (final c in cookies) {
      final d = c.domain.replaceFirst(RegExp(r'^\.'), '');
      final parts = d.split('.');
      final base = parts.length > 2 ? parts.sublist(parts.length - 2).join('.') : d;
      groups.putIfAbsent(base, () => []).add(c);
    }
    for (final e in groups.entries) {
      await App.accounts.upsert(SiteAccount(id: newId(), name: '${e.key}（导入）', domain: e.key, cookies: e.value));
    }
    if (context.mounted) toast(context, '已导入 ${groups.length} 个网站的登录信息');
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionBar(
          subtitle: '',
          trailing: Wrap(
            spacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: () => _importFile(context),
                icon: const Icon(Icons.file_open_outlined, size: 16),
                label: const Text('导入 cookies.txt'),
              ),
              OutlinedButton.icon(
                onPressed: () => _manual(context),
                icon: const Icon(Icons.edit_note_rounded, size: 18),
                label: const Text('手动添加'),
              ),
              if (hasBrowser)
                FilledButton.icon(
                  onPressed: () => Shell.index.value = 1,
                  icon: const Icon(Icons.login_rounded, size: 17),
                  label: const Text('在浏览器中登录'),
                ),
            ],
          ),
        ),
        Expanded(
          child: ListenableBuilder(
            listenable: App.accounts,
            builder: (context, _) {
              final list = App.accounts.accounts;
              if (list.isEmpty) {
                return const Center(
                  child: Text(
                    '在「浏览器」中登录网站后，点击「保存登录」',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: XColors.dim, height: 1.7),
                  ),
                );
              }
              return ListView.separated(
                padding: const EdgeInsets.fromLTRB(40, 0, 40, 32),
                itemCount: list.length,
                separatorBuilder: (_, _) => const SizedBox(height: 8),
                itemBuilder: (context, i) {
                  final a = list[i];
                  final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
                  final expired = a.cookies.isNotEmpty && a.cookies.every((c) => c.expires != null && c.expires! < now);
                  final d = a.savedAt;
                  return Panel(
                    padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
                    child: Row(
                      children: [
                        const Icon(Icons.verified_user_outlined, color: XColors.goldDark, size: 22),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(a.name, style: const TextStyle(fontWeight: FontWeight.w500)),
                              const SizedBox(height: 3),
                              Text(
                                '${a.domain} · ${a.cookies.length} 条 Cookie · 保存于 ${d.year}-${_pad(d.month)}-${_pad(d.day)} ${_pad(d.hour)}:${_pad(d.minute)}',
                                style: const TextStyle(fontSize: 12, color: XColors.textMuted),
                              ),
                            ],
                          ),
                        ),
                        if (expired) const StatusChip('可能已过期', XColors.red),
                        IconButton(
                          tooltip: '编辑',
                          iconSize: 18,
                          color: XColors.textMuted,
                          onPressed: () => _manual(context, edit: a),
                          icon: const Icon(Icons.edit_outlined),
                        ),
                        IconButton(
                          tooltip: '删除',
                          iconSize: 18,
                          color: XColors.textMuted,
                          onPressed: () async {
                            if (await confirm(context, '删除账号', '删除「${a.name}」的登录信息？', ok: '删除')) {
                              await App.accounts.remove(a.id);
                            }
                          },
                          icon: const Icon(Icons.delete_outline_rounded),
                        ),
                      ],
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

String _pad(int n) => n.toString().padLeft(2, '0');
