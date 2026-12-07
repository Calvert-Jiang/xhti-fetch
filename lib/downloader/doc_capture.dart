import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

/// 文档网站：粘贴这些网址时在内置浏览器里打开再存成 PDF（它们不让程序直接请求）喵～
final docSitePattern = RegExp(
    r'(wenku\.baidu\.com/(view|aggs|share)/|wk\.baidu\.com/view/|doc88\.com/p-|docin\.com/p-|book118\.com/)',
    caseSensitive: false);

/// 认得的阅读器：每一页在网页里对应的元素；认不出来就把整个网页一屏一屏地存喵～
const _pageSelectors = [
  '.creader-root .pageNo', // 百度文库
  '.reader-page', // 百度文库旧版阅读器
  '.outer_page', // 道客巴巴
  '.webpreview-item', // 原创力文档
];

/// 网页里有没有认得的文档页（验证码、登录页上没有）喵～
String get hasDocPagesJs =>
    '${jsonEncode(_pageSelectors)}.some(s => [...document.querySelectorAll(s)].some(e => e.getBoundingClientRect().height > 100))';

/// 在网页里装一个小助手：找出每一页、藏起浮在页面上的栏和弹窗、帮忙滚动和量位置喵～
String get _setupJs => '''
(() => {
  const sels = ${jsonEncode(_pageSelectors)};
  let pages = null;
  for (const s of sels) {
    const l = [...document.querySelectorAll(s)].filter(e => e.getBoundingClientRect().height > 100);
    if (l.length) { pages = l; break; }
  }
  const root = document.scrollingElement || document.documentElement;
  const scroller = (el) => {
    for (let n = el.parentElement; n && n !== document.body && n !== document.documentElement; n = n.parentElement) {
      const s = getComputedStyle(n);
      if (/(auto|scroll)/.test(s.overflowY) && n.scrollHeight > n.clientHeight + 5) return n;
    }
    return root;
  };
  const scrolled = [[root, root.scrollTop]];
  if (pages) { const sc = scroller(pages[0]); if (sc !== root) scrolled.push([sc, sc.scrollTop]); }
  const hidden = [];
  for (const e of document.querySelectorAll('body *')) {
    const s = getComputedStyle(e);
    if ((s.position === 'fixed' || s.position === 'sticky') && !(pages && pages.some(p => e.contains(p)))) {
      hidden.push([e, e.style.getPropertyValue('visibility'), e.style.getPropertyPriority('visibility')]);
      e.style.setProperty('visibility', 'hidden', 'important');
    }
  }
  const target = (i) => pages ? pages[i] : root;
  const box = (i) => {
    const el = target(i);
    const sc = pages ? scroller(el) : root;
    const r = pages ? el.getBoundingClientRect() : { top: -root.scrollTop, left: 0, width: root.clientWidth, height: root.scrollHeight };
    const vw = document.documentElement.clientWidth, vh = window.innerHeight;
    let v = { top: 0, left: 0, bottom: vh, right: vw };
    if (sc !== root) {
      const c = sc.getBoundingClientRect();
      v = { top: Math.max(0, c.top), left: Math.max(0, c.left), bottom: Math.min(vh, c.bottom), right: Math.min(vw, c.right) };
    }
    return { sc, r, v, vw, vh };
  };
  window.__xf = {
    count: pages ? pages.length : 1,
    // 滚到第 i 页的 off 处，让它出现在可见区域顶部喵～
    go(i, off, shift) {
      const { sc, r, v } = box(i);
      sc.scrollTop += r.top - v.top + off - shift;
    },
    measure(i) {
      const { r, v, vw, vh } = box(i);
      let vt = v.top, vb = v.bottom;
      if (pages) {
        // 只要真正露出这一页的那一段：一行一行地看，被别的东西（工具栏、渐隐遮罩）挡住的地方不要喵～
        const el = pages[i];
        const xs = [0.12, 0.5, 0.88].map(f => r.left + r.width * f).filter(x => x > v.left && x < v.right);
        const clear = (y) => xs.every(x => { const h = document.elementFromPoint(x, y); return h && (h === el || el.contains(h)); });
        const from = Math.max(v.top, r.top), to = Math.min(v.bottom, r.bottom);
        let y = from;
        while (y < to && !clear(y + 1)) y += 4;
        const start = y;
        while (y < to && clear(y + 1)) y += 4;
        vt = start; vb = Math.min(y, to);
      }
      return JSON.stringify({ top: r.top, left: r.left, width: r.width, height: r.height,
        vt, vl: v.left, vb, vr: v.right, ct: v.top, vw, vh });
    },
    done() {
      for (const [e, val, pri] of hidden) {
        if (val) e.style.setProperty('visibility', val, pri); else e.style.removeProperty('visibility');
      }
      for (const [el, top] of scrolled) el.scrollTop = top;
      delete window.__xf;
    },
  };
  return JSON.stringify({ count: window.__xf.count, paged: !!pages });
})()
''';

class _Slice {
  _Slice(this.png, this.x, this.y, this.w, this.h);
  final Uint8List png;
  final int x, y, w, h;
}

/// 把网页里看得到的内容存成 PDF：认得的阅读器一页对一页，认不出来就一屏一页喵～
/// 只存已经显示出来的内容，不去点「展开全文」，也不碰会员限制喵～
Future<File> captureDocument(
  InAppWebViewController web, {
  required String title,
  required String outDir,
  void Function(int done, int total)? onProgress,
  bool Function()? canceled,
}) async {
  final info = jsonDecode('${await web.evaluateJavascript(source: _setupJs)}') as Map;
  final count = (info['count'] as num).toInt();
  final paged = info['paged'] == true;
  final pages = <({Uint8List jpg, double w, double h})>[];
  try {
    for (var i = 0; i < count; i++) {
      if (canceled?.call() ?? false) throw const _Canceled();
      onProgress?.call(i, count);
      final slices = <_Slice>[];
      double covered = 0, cssWidth = 0, shift = 0;
      var nudged = false;
      for (var guard = 0; guard < 400; guard++) {
        await web.evaluateJavascript(source: 'window.__xf.go($i, $covered, $shift)');
        // 等它把这一段画出来（很多阅读器滚到才渲染）喵～
        await Future.delayed(Duration(milliseconds: guard == 0 ? 900 : 500));
        final m = jsonDecode('${await web.evaluateJavascript(source: 'window.__xf.measure($i)')}') as Map;
        double d(String k) => (m[k] as num).toDouble();
        final top = d('top'), height = d('height');
        final visTop = max(top, d('vt')), visBottom = min(top + height, d('vb'));
        // 可见区域顶上被挡住了一截：往下挪一点，让还没截的部分落在露出来的地方喵～
        if (visTop - top > covered + 1 && !nudged && d('vt') > d('ct')) {
          shift = d('vt') - d('ct');
          nudged = true;
          continue;
        }
        nudged = false;
        final from = max(visTop - top, covered), to = visBottom - top;
        if (to - from < 1) break; // 滚不动了喵～
        final left = max(d('left'), d('vl')), right = min(d('left') + d('width'), d('vr'));
        cssWidth = right - left;
        final shot = await web.takeScreenshot(
            screenshotConfiguration: ScreenshotConfiguration(compressFormat: CompressFormat.PNG));
        if (shot == null) throw Exception('截图失败');
        // PNG 文件头第 16~19 字节就是宽度，不用整张解码喵～
        final pngWidth = ByteData.sublistView(shot, 16, 20).getUint32(0);
        final scale = pngWidth / d('vw');
        final s = _Slice(shot, (left * scale).round(), ((top + from) * scale).round(), (cssWidth * scale).round(),
            ((to - from) * scale).round());
        if (paged) {
          slices.add(s);
        } else {
          // 不认得的网页：每一屏单独一页，免得拼出一张几万像素高的图喵～
          final jpg = await Isolate.run(() => _stitch([s]));
          pages.add((jpg: jpg, w: cssWidth, h: to - from));
        }
        covered = to;
        if (covered >= height - 1) break;
      }
      if (paged && slices.isNotEmpty) {
        final jpg = await Isolate.run(() => _stitch(slices));
        pages.add((jpg: jpg, w: cssWidth, h: covered));
      }
    }
  } finally {
    try {
      await web.evaluateJavascript(source: 'window.__xf && window.__xf.done()');
    } catch (_) {}
  }
  if (pages.isEmpty) throw Exception('没有找到可以保存的内容');
  onProgress?.call(count, count);

  final doc = pw.Document(title: title);
  for (final pg in pages) {
    // 网页的 1px 当成 0.75pt，和打印时一样大喵～
    final format = PdfPageFormat(pg.w * .75, pg.h * .75);
    final image = pw.MemoryImage(pg.jpg);
    doc.addPage(pw.Page(
      pageFormat: format,
      margin: pw.EdgeInsets.zero,
      build: (_) => pw.Image(image, fit: pw.BoxFit.fill),
    ));
  }
  final bytes = await doc.save();
  await Directory(outDir).create(recursive: true);
  final file = _uniqueFile(outDir, _safeName(title));
  await file.writeAsBytes(bytes);
  return file;
}

class _Canceled implements Exception {
  const _Canceled();
  @override
  String toString() => '已取消';
}

/// 把一页的几段截图裁好、上下拼起来，压成 JPEG 喵～
Uint8List _stitch(List<_Slice> slices) {
  final parts = [
    for (final s in slices)
      () {
        final full = img.decodePng(s.png)!;
        final x = s.x.clamp(0, full.width - 1), y = s.y.clamp(0, full.height - 1);
        return img.copyCrop(full,
            x: x, y: y, width: min(s.w, full.width - x), height: min(s.h, full.height - y));
      }(),
  ];
  final w = parts.map((e) => e.width).reduce(max);
  final h = parts.fold<int>(0, (a, e) => a + e.height);
  final out = img.Image(width: w, height: h, backgroundColor: img.ColorRgb8(255, 255, 255));
  img.fill(out, color: img.ColorRgb8(255, 255, 255));
  var y = 0;
  for (final part in parts) {
    img.compositeImage(out, part, dstX: 0, dstY: y);
    y += part.height;
  }
  return Uint8List.fromList(img.encodeJpg(out, quality: 90));
}

String _safeName(String title) {
  var t = title
      .replaceAll(RegExp(r'\s*[-_|]\s*(百度文库|道客巴巴|豆丁网|原创力文档).*$'), '')
      .replaceAll(RegExp(r'[\\/:*?"<>|\r\n\t]'), ' ')
      .trim();
  if (t.isEmpty) t = '文档';
  if (t.length > 120) t = t.substring(0, 120);
  return t;
}

File _uniqueFile(String dir, String name) {
  var f = File(p.join(dir, '$name.pdf'));
  for (var i = 2; f.existsSync(); i++) {
    f = File(p.join(dir, '$name ($i).pdf'));
  }
  return f;
}
