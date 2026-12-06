import 'models.dart';

/// 不按规则时，根据网址自动决定用哪些内核、按什么顺序试。
List<String> defaultEnginesFor(String url) {
  final uri = Uri.tryParse(url);
  final host = uri?.host.toLowerCase() ?? '';
  final path = uri?.path.toLowerCase() ?? '';

  bool hostIs(List<String> domains) =>
      domains.any((d) => host == d || host.endsWith('.$d'));

  if (RegExp(r'\.(m3u8|mpd)$').hasMatch(path)) return ['m3u8', 'ytdlp'];
  if (RegExp(r'\.(mp4|mkv|webm|flv|mov|m4a|mp3|aac|flac|wav|zip|7z|rar|exe|dmg|apk|pdf|iso)$')
      .hasMatch(path)) {
    return ['aria2', 'ytdlp'];
  }
  if (hostIs(['pixiv.net', 'pinterest.com',
      'deviantart.com', 'artstation.com', 'imgur.com', 'danbooru.donmai.us'])) {
    return ['gallerydl', 'ytdlp'];
  }
  // B站：yt-dlp 不登录也能拿 1080P（lux 只有 480P），借 aria2 还快得多，所以先用 yt-dlp喵～
  if (hostIs(['bilibili.com', 'b23.tv'])) return ['ytdlp', 'lux'];
  // 其他国内网站默认先用 lux（用户要求，2026-12-05）喵～
  if (hostIs(['douyin.com', 'iesdouyin.com', 'ixigua.com', 'youku.com', 'iqiyi.com',
      'mgtv.com', 'acfun.cn', 'kuaishou.com', 'weibo.com', 'weibo.cn', 'zhihu.com',
      'qq.com', 'huya.com', 'douyu.com', 'xiaohongshu.com', 'xhslink.com', 'tiktok.com'])) {
    return ['lux', 'ytdlp', 'gallerydl'];
  }
  return ['ytdlp', 'lux', 'gallerydl', 'm3u8'];
}

class EnginePlan {
  EnginePlan(this.engines, this.rule);
  final List<String> engines;
  final SiteRule? rule;
}

EnginePlan planFor(DownloadTask t, SiteRule? rule) {
  if (t.engineOverride != null) return EnginePlan([t.engineOverride!], rule);
  if (rule != null && rule.engines.isNotEmpty) return EnginePlan(rule.engines, rule);
  var engines = defaultEnginesFor(t.url);
  // lux 不能选画质、编码，不能下封面、弹幕：选了这些时让 yt-dlp 排第一喵～
  final needYtdlp = t.quality != 'best' || t.codec != 'h264' || t.cover || t.danmaku;
  if (needYtdlp && engines.first == 'lux' && engines.contains('ytdlp')) {
    engines = ['ytdlp', ...engines.where((e) => e != 'ytdlp')];
  }
  return EnginePlan(engines, null);
}
