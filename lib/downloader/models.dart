import 'dart:math';

String newId() {
  final r = Random();
  return DateTime.now().microsecondsSinceEpoch.toRadixString(36) +
      r.nextInt(1 << 20).toRadixString(36);
}

enum TaskStatus { queued, running, merging, done, failed, canceled }

extension TaskStatusText on TaskStatus {
  String get label => switch (this) {
        TaskStatus.queued => '排队中',
        TaskStatus.running => '下载中',
        TaskStatus.merging => '合并中',
        TaskStatus.done => '已完成',
        TaskStatus.failed => '失败',
        TaskStatus.canceled => '已取消',
      };
  bool get isActive => this == TaskStatus.running || this == TaskStatus.merging;
}

/// 画质选项。音频 = 只要声音。
const qualityOptions = <String, String>{
  'best': '最佳画质',
  '2160': '4K 以内',
  '1080': '1080p 以内',
  '720': '720p 以内',
  '480': '480p 以内',
  'audio': '仅音频',
};

class DownloadTask {
  DownloadTask({
    required this.id,
    required this.url,
    required this.outputDir,
    this.quality = 'best',
    this.codec = 'h264',
    this.playlist = false,
    this.playlistItems = '',
    this.subs = false,
    this.danmaku = false,
    this.cover = false,
    this.engineOverride,
    this.accountId,
    this.headers = const {},
    this.audioUrl,
    this.title,
    this.thumbnail,
    this.status = TaskStatus.queued,
    DateTime? created,
  }) : created = created ?? DateTime.now();

  final String id;
  final String url;
  final String outputDir;
  final String quality;
  final String codec; // h264 / h265 / av1 / any
  final bool playlist; // 合集、播放列表全部下载
  final String playlistItems; // 下哪几集，比如「1-10」「3,5,8」；空 = 全部
  final bool subs; // 字幕
  final bool danmaku; // 弹幕（B站等）
  final bool cover; // 封面

  /// 指定内核；为空则自动选择并在失败时换下一个。
  final String? engineOverride;

  /// 指定账号；为空则按网址域名自动匹配；'none' 表示不用登录。
  final String? accountId;

  /// 额外请求头（嗅探到的地址需要带 Referer / User-Agent / Cookie）。
  final Map<String, String> headers;

  /// 画面和声音分开的视频：url 是画面，这里是声音，下完后合并喵～
  final String? audioUrl;

  String? title;
  String? thumbnail;
  TaskStatus status;
  final DateTime created;

  double progress = -1; // 0..1，-1 表示未知
  String speed = '';
  String eta = '';
  String? engineUsed;
  String? error;
  String? outputFile;
  final List<String> attempts = []; // 每个内核的尝试结果
  final List<String> log = [];

  void addLog(String line) {
    log.add(line);
    if (log.length > 400) log.removeRange(0, log.length - 400);
  }

  void resetForRun() {
    progress = -1;
    speed = '';
    eta = '';
    error = null;
    engineUsed = null;
    attempts.clear();
    log.clear();
  }

  String get displayTitle => (title?.trim().isNotEmpty ?? false) ? title! : url;

  Map<String, dynamic> toJson() => {
        'id': id,
        'url': url,
        'outputDir': outputDir,
        'quality': quality,
        'codec': codec,
        'playlist': playlist,
        'playlistItems': playlistItems,
        'subs': subs,
        'danmaku': danmaku,
        'cover': cover,
        'engineOverride': engineOverride,
        'accountId': accountId,
        'headers': headers,
        'audioUrl': audioUrl,
        'title': title,
        'thumbnail': thumbnail,
        'status': status.name,
        'created': created.toIso8601String(),
        'engineUsed': engineUsed,
        'error': error,
        'outputFile': outputFile,
        'attempts': attempts,
      };

  factory DownloadTask.fromJson(Map<String, dynamic> m) {
    final t = DownloadTask(
      id: m['id'],
      url: m['url'],
      outputDir: m['outputDir'],
      quality: m['quality'] ?? 'best',
      codec: m['codec'] ?? 'h264',
      playlist: m['playlist'] == true,
      playlistItems: m['playlistItems'] ?? '',
      subs: m['subs'] == true,
      danmaku: m['danmaku'] == true,
      cover: m['cover'] == true,
      engineOverride: m['engineOverride'],
      accountId: m['accountId'],
      headers: Map<String, String>.from(m['headers'] ?? const {}),
      audioUrl: m['audioUrl'],
      title: m['title'],
      thumbnail: m['thumbnail'],
      status: TaskStatus.values.asNameMap()[m['status']] ?? TaskStatus.failed,
      created: DateTime.tryParse(m['created'] ?? ''),
    );
    t.engineUsed = m['engineUsed'];
    t.error = m['error'];
    t.outputFile = m['outputFile'];
    t.attempts.addAll(List<String>.from(m['attempts'] ?? const []));
    if (t.status.isActive || t.status == TaskStatus.queued) {
      // 程序上次关闭时还没下完。已下载的部分大多能续传，点重试即可。
      t.status = TaskStatus.failed;
      t.error = '程序关闭导致下载中断，可点击「重试」继续';
    }
    if (t.status == TaskStatus.done) t.progress = 1;
    return t;
  }
}

/// 网站规则：网址匹配后，用指定的内核顺序、账号和额外参数。
class SiteRule {
  SiteRule({
    required this.id,
    required this.name,
    required this.pattern,
    required this.engines,
    this.accountId,
    Map<String, String>? extraArgs,
    this.enabled = true,
  }) : extraArgs = extraArgs ?? {};

  final String id;
  String name;

  /// 通配符，* 表示任意文字，例如 *bilibili.com/video/*。
  /// 只写一段文字也行，表示「网址里包含它」。
  String pattern;
  List<String> engines;
  String? accountId;
  Map<String, String> extraArgs; // 内核 id → 额外命令行参数
  bool enabled;

  bool matches(String url) {
    if (!enabled || pattern.trim().isEmpty) return false;
    final escaped = pattern
        .trim()
        .split('*')
        .map(RegExp.escape)
        .join('.*');
    return RegExp(escaped, caseSensitive: false).hasMatch(url);
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'pattern': pattern,
        'engines': engines,
        'accountId': accountId,
        'extraArgs': extraArgs,
        'enabled': enabled,
      };

  factory SiteRule.fromJson(Map<String, dynamic> m) => SiteRule(
        id: m['id'],
        name: m['name'] ?? '',
        pattern: m['pattern'] ?? '',
        engines: List<String>.from(m['engines'] ?? const []),
        accountId: m['accountId'],
        extraArgs: Map<String, String>.from(m['extraArgs'] ?? const {}),
        enabled: m['enabled'] ?? true,
      );
}

class StoredCookie {
  StoredCookie({
    required this.name,
    required this.value,
    required this.domain,
    this.path = '/',
    this.secure = false,
    this.httpOnly = false,
    this.expires,
  });

  final String name;
  final String value;
  final String domain;
  final String path;
  final bool secure;
  final bool httpOnly;
  final int? expires; // 秒级时间戳；空 = 会话 Cookie

  Map<String, dynamic> toJson() => {
        'name': name,
        'value': value,
        'domain': domain,
        'path': path,
        'secure': secure,
        'httpOnly': httpOnly,
        'expires': expires,
      };

  factory StoredCookie.fromJson(Map<String, dynamic> m) => StoredCookie(
        name: m['name'],
        value: m['value'],
        domain: m['domain'],
        path: m['path'] ?? '/',
        secure: m['secure'] ?? false,
        httpOnly: m['httpOnly'] ?? false,
        expires: m['expires'],
      );
}

/// 一个网站的登录状态（从内置浏览器保存下来的 Cookie）。
class SiteAccount {
  SiteAccount({
    required this.id,
    required this.name,
    required this.domain,
    required this.cookies,
    DateTime? savedAt,
  }) : savedAt = savedAt ?? DateTime.now();

  final String id;
  String name;
  String domain; // 例如 bilibili.com
  List<StoredCookie> cookies;
  DateTime savedAt;

  bool matchesHost(String host) {
    final d = domain.toLowerCase().replaceFirst(RegExp(r'^\.'), '');
    final h = host.toLowerCase();
    return h == d || h.endsWith('.$d');
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'domain': domain,
        'cookies': cookies.map((c) => c.toJson()).toList(),
        'savedAt': savedAt.toIso8601String(),
      };

  factory SiteAccount.fromJson(Map<String, dynamic> m) => SiteAccount(
        id: m['id'],
        name: m['name'] ?? '',
        domain: m['domain'] ?? '',
        cookies: (m['cookies'] as List? ?? const [])
            .map((e) => StoredCookie.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
        savedAt: DateTime.tryParse(m['savedAt'] ?? ''),
      );
}
