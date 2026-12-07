import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

import 'engines/engine.dart';
import 'queue.dart';

/// 合集里的一个视频喵～
class ListEntry {
  ListEntry(this.index, this.title, this.duration, {this.url});

  final int index; // 从 1 开始，对应 yt-dlp 的 -I 和 lux 的 --items 喵～
  final String title;
  final int? duration; // 秒喵～
  final String? url; // UP 主的视频各自是独立的网址，选中后一个视频一个任务喵～
}

/// 读出合集里有哪些视频；不是合集（只有一个视频）时返回空列表，读不出来时返回 null 喵～
/// onProgress 报告已读到几个、一共几个（UP 主视频多时要翻很多页）喵～
Future<List<ListEntry>?> readPlaylist(DownloadQueue q, String url,
    {void Function(int loaded, int total)? onProgress}) async {
  final mid = RegExp(r'space\.bilibili\.com/(\d+)').firstMatch(url)?.group(1);
  if (mid != null) {
    final r = await _bilibiliSpace(q, mid, onProgress);
    if (r != null) return r;
  }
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

// ---------- B站 UP 主主页 ----------
// 先用不需要签名的投稿搜索接口；不行再按 B站网页同样的方式读（wbi 签名 + 浏览器参数，做法参考 yt-dlp）喵～

const _mixinTab = [
  46, 47, 18, 2, 53, 8, 23, 32, 15, 50, 10, 31, 58, 3, 45, 35, 27, 43, 5, 49, 33, 9, 42, 19, 29, 28, 14, 39, 12, 38, 41, //
  13, 37, 48, 7, 16, 24, 55, 40, 61, 26, 17, 0, 1, 60, 51, 30, 4, 22, 25, 54, 21, 56, 59, 6, 63, 57, 62, 11, 36, 20, 34,
  44, 52,
];

Future<List<ListEntry>?> _bilibiliSpace(
    DownloadQueue q, String mid, void Function(int, int)? onProgress) async {
  final rnd = Random();
  String hex(int n) => List.generate(n, (_) => rnd.nextInt(16).toRadixString(16)).join();
  // 有保存的 B站登录就带上（风控宽松很多），没有就用一个随机的 buvid3 喵～
  final account = q.accounts.forUrl('https://space.bilibili.com/$mid');
  final login = account != null ? q.accounts.cookieHeader(account, 'https://api.bilibili.com/') : '';
  final cookie = [
    if (!login.contains('buvid3=')) 'buvid3=${hex(8)}-${hex(4)}-${hex(4)}-${hex(4)}-${hex(12)}infoc',
    if (login.isNotEmpty) login,
  ].join('; ');
  final headers = {
    'User-Agent': browserUserAgent,
    'Referer': 'https://space.bilibili.com/$mid/video',
    'Origin': 'https://space.bilibili.com',
    'Accept-Language': 'zh-CN,zh;q=0.9',
    'Cookie': cookie,
  };
  final quick = await _spaceByKeywords(mid, headers, onProgress);
  if (quick != null) return quick;
  try {
    final nav = jsonDecode((await http
            .get(Uri.parse('https://api.bilibili.com/x/web-interface/nav'), headers: headers)
            .timeout(const Duration(seconds: 15)))
        .body) as Map;
    final img = nav['data']['wbi_img'] as Map;
    String stem(String u) => u.split('/').last.split('.').first;
    final lookup = stem('${img['img_url']}') + stem('${img['sub_url']}');
    final key = _mixinTab.map((i) => lookup[i]).join().substring(0, 32);

    final out = <ListEntry>[];
    var total = 0;
    for (var pn = 1;; pn++) {
      final params = <String, String>{
        'keyword': '',
        'mid': mid,
        'order': 'pubdate',
        'order_avoided': 'true',
        'platform': 'web',
        'pn': '$pn',
        'ps': '30',
        'tid': '0',
        'web_location': '333.1387',
        'special_type': '',
        'index': '0',
        ..._dmParams(rnd),
        'wts': '${DateTime.now().millisecondsSinceEpoch ~/ 1000}',
      };
      final keys = params.keys.toList()..sort();
      final query = keys
          .map((k) => '$k=${Uri.encodeQueryComponent(params[k]!.replaceAll(RegExp(r"[!'()*]"), ''))}')
          .join('&');
      final sign = md5.convert(utf8.encode('$query$key')).toString();
      final m = await _getJson(Uri.parse('https://api.bilibili.com/x/space/wbi/arc/search?$query&w_rid=$sign'), headers);
      if (m == null) return out.isEmpty ? null : out;
      final data = m['data'] as Map;
      total = (data['page']['count'] as num).toInt();
      final list = ((data['list'] as Map?)?['vlist'] as List?)?.cast<Map>() ?? const [];
      for (final v in list) {
        out.add(ListEntry(out.length + 1, '${v['title'] ?? ''}', _parseLength('${v['length'] ?? ''}'),
            url: 'https://www.bilibili.com/video/${v['bvid']}'));
      }
      onProgress?.call(out.length, total);
      if (list.isEmpty || out.length >= total) break;
      // 翻页慢一点，免得被 B站当成机器人喵～
      await Future.delayed(Duration(milliseconds: 400 + rnd.nextInt(400)));
    }
    onProgress?.call(out.length, out.length);
    return out;
  } catch (_) {
    return null;
  }
}

/// 翻页时被 B站限流（412 或 -352/-412）就歇一下再试一次喵～
Future<Map?> _getJson(Uri uri, Map<String, String> headers) async {
  for (var attempt = 0; attempt < 2; attempt++) {
    if (attempt > 0) await Future.delayed(const Duration(milliseconds: 2500));
    try {
      final r = await http.get(uri, headers: headers).timeout(const Duration(seconds: 15));
      if (r.statusCode != 200) continue;
      final m = jsonDecode(utf8.decode(r.bodyBytes)) as Map;
      if (m['code'] == 0) return m;
    } catch (_) {}
  }
  return null;
}

/// 「按关键词搜 UP 主投稿」接口：不用签名，风控也宽松，一页 100 个喵～
Future<List<ListEntry>?> _spaceByKeywords(
    String mid, Map<String, String> headers, void Function(int, int)? onProgress) async {
  final out = <ListEntry>[];
  try {
    for (var pn = 1;; pn++) {
      final m = await _getJson(
          Uri.parse('https://api.bilibili.com/x/series/recArchivesByKeywords'
              '?mid=$mid&keywords=&ps=100&pn=$pn&orderby=pubdate'),
          headers);
      if (m == null) return out.isEmpty ? null : out;
      final data = m['data'] as Map;
      final total = ((data['page'] as Map?)?['total'] as num?)?.toInt() ?? 0;
      final list = (data['archives'] as List?)?.cast<Map>() ?? const [];
      for (final v in list) {
        out.add(ListEntry(out.length + 1, '${v['title'] ?? ''}', (v['duration'] as num?)?.toInt(),
            url: 'https://www.bilibili.com/video/${v['bvid']}'));
      }
      onProgress?.call(out.length, total);
      // 接口偶尔会少给一两个，按页数判断有没有翻完喵～
      if (list.isEmpty || pn * 100 >= total) break;
      await Future.delayed(const Duration(milliseconds: 300));
    }
    // 正常翻完了：接口自己少给的（充电专属、隐藏的视频）不算没读全喵～
    onProgress?.call(out.length, out.length);
    return out;
  } catch (_) {
    return out.isEmpty ? null : out;
  }
}

/// 模拟浏览器指纹参数（没有这些 B站会返回 -352）喵～
Map<String, String> _dmParams(Random rnd) {
  const chars = '0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ!"#\$%&\'()*+,-./:;<=>?@[\\]^_`{|}~ ';
  String text(int min, int max) => List.generate(min + rnd.nextInt(max - min + 1), (_) => chars[rnd.nextInt(chars.length)]).join();
  String b64(String s) {
    final e = base64.encode(utf8.encode(s));
    return e.substring(0, e.length - 2);
  }

  const screens = [[1920, 1080], [1366, 768], [1536, 864], [1280, 720], [2560, 1440], [1440, 900], [1600, 900]];
  final sc = screens[rnd.nextInt(screens.length)];
  final w = rnd.nextInt(114);
  final o = rnd.nextInt(514);
  final top = rnd.nextInt(101);
  final inter = jsonEncode({
    'ds': [],
    'wh': [2 * sc[0] + 2 * sc[1] + 3 * w, 4 * sc[0] - sc[1] + w, w],
    'of': [3 * top + o, 4 * top + 2 * o, o],
  });
  return {
    'dm_img_list': '[]',
    'dm_img_str': b64(text(16, 64)),
    'dm_cover_img_str': b64(text(32, 128)),
    'dm_img_inter': inter,
  };
}

/// "12:34" 或 "1:02:03" → 秒喵～
int? _parseLength(String s) {
  final parts = s.split(':').map(int.tryParse).toList();
  if (parts.isEmpty || parts.any((e) => e == null)) return null;
  return parts.fold<int>(0, (a, b) => a * 60 + b!);
}
