import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'engines/engine.dart';
import 'queue.dart';

/// 合集里的一个视频喵～
class ListEntry {
  ListEntry(this.index, this.title, this.duration);

  final int index; // 从 1 开始，对应 yt-dlp 的 -I 和 lux 的 --items 喵～
  final String title;
  final int? duration; // 秒喵～
}

/// 读出合集里有哪些视频；不是合集（只有一个视频）时返回空列表，读不出来时返回 null 喵～
Future<List<ListEntry>?> readPlaylist(DownloadQueue q, String url) async {
  final bv = RegExp(r'bilibili\.com/video/(BV[0-9A-Za-z]{10})').firstMatch(url)?.group(1);
  if (bv != null) {
    // B站分 P：yt-dlp 的快速列表里没有标题，直接问 B站喵～
    final r = await _bilibiliPages(bv);
    if (r != null) return r;
  }
  return _ytdlpList(q, url);
}

Future<List<ListEntry>?> _bilibiliPages(String bv) async {
  try {
    final r = await http.get(Uri.parse('https://api.bilibili.com/x/player/pagelist?bvid=$bv'),
        headers: {'User-Agent': browserUserAgent, 'Referer': 'https://www.bilibili.com/'}).timeout(const Duration(seconds: 10));
    final m = jsonDecode(utf8.decode(r.bodyBytes)) as Map;
    if (m['code'] != 0) return null;
    final pages = (m['data'] as List).cast<Map>();
    if (pages.length <= 1) return [];
    return [
      for (final e in pages)
        ListEntry((e['page'] as num).toInt(), '${e['part'] ?? ''}', (e['duration'] as num?)?.toInt()),
    ];
  } catch (_) {
    return null;
  }
}

Future<List<ListEntry>?> _ytdlpList(DownloadQueue q, String url) async {
  await q.engines.ready;
  final bin = q.engines.pathOf('ytdlp');
  if (bin == null) return null;
  try {
    final account = q.accounts.forUrl(url);
    final r = await Process.run(
      bin,
      [
        '--ignore-config',
        '-J',
        '--flat-playlist',
        '--yes-playlist',
        if (account != null) ...['--cookies', await q.accounts.writeCookieFile(account)],
        if (q.settings.proxy.isNotEmpty) ...['--proxy', q.settings.proxy],
        '--',
        url,
      ],
      environment: const {'PYTHONIOENCODING': 'utf-8', 'PYTHONUTF8': '1'},
      stdoutEncoding: const Utf8Codec(allowMalformed: true),
      stderrEncoding: const Utf8Codec(allowMalformed: true),
    ).timeout(const Duration(seconds: 60));
    if (r.exitCode != 0) return null;
    final m = jsonDecode(r.stdout as String) as Map<String, dynamic>;
    final entries = (m['entries'] as List?)?.cast<Map>() ?? const [];
    if (entries.length <= 1) return [];
    return [
      for (var i = 0; i < entries.length; i++)
        ListEntry(i + 1, '${entries[i]['title'] ?? ''}', (entries[i]['duration'] as num?)?.toInt()),
    ];
  } catch (_) {
    return null;
  }
}

/// [1,2,3,5,7,8] → "1-3,5,7-8"喵～
String compactItems(List<int> picked) {
  final s = [...picked]..sort();
  final out = <String>[];
  for (var i = 0; i < s.length;) {
    var j = i;
    while (j + 1 < s.length && s[j + 1] == s[j] + 1) {
      j++;
    }
    out.add(i == j ? '${s[i]}' : '${s[i]}-${s[j]}');
    i = j + 1;
  }
  return out.join(',');
}
