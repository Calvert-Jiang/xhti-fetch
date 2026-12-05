// 插件和 XHTI Fetch 通信的公共代码喵～
// 程序在本机 127.0.0.1 上开了一个小接口，只接受浏览器插件的请求喵～

const PORTS = [47811, 47812, 47813];

let cachedPort = null;

/** 找到正在运行的 XHTI Fetch，返回端口；没开就返回 null 喵～ */
export async function findApp() {
  const tryPorts = cachedPort ? [cachedPort, ...PORTS.filter((p) => p !== cachedPort)] : PORTS;
  for (const port of tryPorts) {
    try {
      const r = await fetch(`http://127.0.0.1:${port}/ping`, { signal: AbortSignal.timeout(800) });
      if (!r.ok) continue;
      const j = await r.json();
      if (j.app === 'XHTI Fetch') {
        cachedPort = port;
        return port;
      }
    } catch (_) {}
  }
  cachedPort = null;
  return null;
}

async function post(path, body) {
  const port = await findApp();
  if (!port) throw new Error('没有找到 XHTI Fetch，请先打开它');
  const r = await fetch(`http://127.0.0.1:${port}${path}`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify(body),
  });
  const j = await r.json().catch(() => ({}));
  if (!r.ok || j.ok === false) throw new Error(j.error || `出错了（${r.status}）`);
  return j;
}

/** 下载一个网页地址（程序自动选内核、自动用已保存的账号）喵～ */
export function sendPage(url) {
  return post('/add', { url });
}

/** 下载嗅探到的媒体地址：带上来源页、浏览器标识和这个地址的 Cookie喵～ */
export async function sendMedia(media) {
  const headers = { Referer: media.pageUrl, 'User-Agent': navigator.userAgent };
  const cookies = await chrome.cookies.getAll({ url: media.url });
  if (cookies.length) headers.Cookie = cookies.map((c) => `${c.name}=${c.value}`).join('; ');
  const engine = media.kind === 'm3u8' || media.kind === 'mpd' ? 'm3u8' : 'aria2';
  return post('/add', { url: media.url, title: media.pageTitle, engine, headers });
}

/** 把这个网站的登录状态同步到程序的「账号」里喵～ */
export async function syncLogin(pageUrl) {
  const host = new URL(pageUrl).hostname;
  const domain = baseDomain(host);
  const cookies = await chrome.cookies.getAll({ domain });
  if (!cookies.length) throw new Error('这个网站还没有登录信息');
  return post('/account', {
    domain,
    cookies: cookies.map((c) => ({
      name: c.name,
      value: c.value,
      domain: c.domain,
      path: c.path,
      secure: c.secure,
      httpOnly: c.httpOnly,
      expirationDate: c.expirationDate,
    })),
  });
}

/** www.bilibili.com → bilibili.com，news.sina.com.cn → sina.com.cn 喵～ */
export function baseDomain(host) {
  const parts = host.split('.');
  if (parts.length <= 2) return host;
  const second = new Set(['com', 'net', 'org', 'gov', 'edu', 'co', 'ac']);
  const n = parts.length;
  if (parts[n - 1].length === 2 && second.has(parts[n - 2]) && n >= 3) {
    return parts.slice(n - 3).join('.');
  }
  return parts.slice(n - 2).join('.');
}

const MEDIA_EXT = /\.(m3u8|mpd|mp4|flv|webm|mov|mkv|m4a|mp3|aac|m4s)(?:$|[?#])/i;
const MEDIA_TYPE = /^(video\/|audio\/|application\/(vnd\.apple\.mpegurl|x-mpegurl|dash\+xml))/i;

/** 判断一个请求是不是视频 / 音频，返回类型；不是就返回 null 喵～ */
export function classify(url, contentType = '') {
  if (!/^https?:/i.test(url)) return null;
  let path = url;
  try {
    path = new URL(url).pathname;
  } catch (_) {}
  const m = MEDIA_EXT.exec(path);
  let ext = m ? m[1].toLowerCase() : null;
  const ct = contentType.toLowerCase();
  if (!ext && MEDIA_TYPE.test(ct)) {
    if (ct.includes('mpegurl')) ext = 'm3u8';
    else if (ct.includes('dash')) ext = 'mpd';
    else if (ct.startsWith('audio/')) ext = 'm4a';
    else ext = 'mp4';
  }
  if (!ext) return null;
  if (ct.startsWith('video/mp2t')) return null; // .ts 分片太多，不列出喵～
  if (ext === 'm3u8') return 'm3u8';
  if (ext === 'mpd') return 'mpd';
  if (ext === 'm4s') return '分段';
  if (['m4a', 'mp3', 'aac'].includes(ext)) return '音频';
  return '视频';
}
