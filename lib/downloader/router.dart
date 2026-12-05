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
  if (hostIs(['pixiv.net', 'xiaohongshu.com', 'xhslink.com', 'pinterest.com',
      'deviantart.com', 'artstation.com', 'imgur.com', 'danbooru.donmai.us'])) {
    return ['gallerydl', 'ytdlp'];
  }
  if (hostIs(['bilibili.com', 'b23.tv', 'douyin.com', 'ixigua.com', 'youku.com',
      'iqiyi.com', 'mgtv.com', 'acfun.cn', 'kuaishou.com', 'weibo.com',
      'weibo.cn', 'zhihu.com', 'qq.com', 'huya.com', 'douyu.com'])) {
    return ['ytdlp', 'lux', 'gallerydl'];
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
  return EnginePlan(defaultEnginesFor(t.url), null);
}
