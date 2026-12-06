// 插件和 XHTI Fetch 通信的公共代码喵～
// 程序在本机 127.0.0.1 上开了一个小接口，只接受浏览器插件的请求喵～

const PORTS = [47811, 47812, 47813];

let cachedPort = null;

// 配对后程序发的密钥，存在插件自己的存储里喵～
async function getToken() {
  return (await chrome.storage.local.get('token')).token || '';
}

function headers(token, json = false) {
  const h = { 'X-XHTI-Fetch': '1' };
  if (token) h['X-XHTI-Token'] = token;
  if (json) h['Content-Type'] = 'application/json';
  return h;
}

/** 找到正在运行的 XHTI Fetch：返回 { port, paired }；没开就返回 null 喵～ */
export async function findApp() {
  const token = await getToken();
  const tryPorts = cachedPort ? [cachedPort, ...PORTS.filter((p) => p !== cachedPort)] : PORTS;
  for (const port of tryPorts) {
    try {
      const r = await fetch(`http://127.0.0.1:${port}/ping`, {
        headers: headers(token),
        signal: AbortSignal.timeout(800),
      });
      if (!r.ok) continue;
      const j = await r.json();
      if (j.app === 'XHTI Fetch') {
        cachedPort = port;
        // 程序那边取消了配对，旧密钥就没用了喵～
        if (token && !j.paired) await chrome.storage.local.remove('token');
        // 0.1.2 及更早的程序还不会配对，ping 里没有 paired 字段喵～
        return { port, paired: !!j.paired, old: !('paired' in j), version: j.version || '' };
      }
    } catch (_) {}
  }
  cachedPort = null;
  return null;
}

async function post(path, body, { needPair = true, timeout = 15000 } = {}) {
  const app = await findApp();
  if (!app) throw new Error('XHTI Fetch 没有打开');
  if (app.old) throw new Error('XHTI Fetch 版本太旧，请更新');
  if (needPair && !app.paired) throw new Error('还没配对');
  const r = await fetch(`http://127.0.0.1:${app.port}${path}`, {
    method: 'POST',
    headers: headers(await getToken(), true),
    body: JSON.stringify(body),
    signal: AbortSignal.timeout(timeout),
  });
  const j = await r.json().catch(() => ({}));
  if (r.status === 401) await chrome.storage.local.remove('token');
  if (!r.ok || j.ok === false) throw new Error(j.error || `出错了（${r.status}）`);
  return j;
}

/** 配对第一步：程序弹窗显示 6 位配对码；记下这次配对的编号，弹窗关了再打开还能接着输喵～ */
export async function startPair() {
  const browser = /Edg\//.test(navigator.userAgent) ? 'Edge' : 'Chrome';
  const j = await post('/pair', { browser }, { needPair: false });
  await chrome.storage.local.set({ pending: { id: j.id, time: Date.now() } });
}

/** 还在等输入的配对（3 分钟内有效）喵～ */
export async function pendingPair() {
  const p = (await chrome.storage.local.get('pending')).pending;
  return p && Date.now() - p.time < 3 * 60 * 1000 ? p : null;
}

/** 配对第二步：输入程序里显示的配对码，对了就拿到密钥喵～ */
export async function confirmPair(code) {
  const p = await pendingPair();
  if (!p) throw new Error('配对已失效，请重新点「配对」');
  try {
    const j = await post('/pair/confirm', { id: p.id, code }, { needPair: false });
    await chrome.storage.local.set({ token: j.token });
    await chrome.storage.local.remove('pending');
  } catch (e) {
    if (/失效|太多/.test(e.message)) await chrome.storage.local.remove('pending');
    throw e;
  }
}

/** 下载一个网页地址（程序自动选内核、自动用已保存的账号）喵～ */
export function sendPage(url) {
  return post('/add', { url });
}

/** 下载嗅探到的媒体地址：带上来源页、浏览器标识和这个地址的 Cookie喵～
 *  audio：画面和声音分开的视频（B站等），把声音地址一起发过去，程序下完自动合并喵～ */
export async function sendMedia(media, audio = null) {
  const headers = { Referer: media.pageUrl, 'User-Agent': navigator.userAgent };
  const cookies = await chrome.cookies.getAll({ url: media.url });
  if (cookies.length) headers.Cookie = cookies.map((c) => `${c.name}=${c.value}`).join('; ');
  const engine = media.kind === 'm3u8' || media.kind === 'mpd' ? 'm3u8' : 'aria2';
  const title = [media.pageTitle, media.label].filter(Boolean).join(' ');
  return post('/add', { url: media.url, title, engine, headers, audioUrl: audio?.url });
}

// B站分段流的编号：…-1-30080.m4s 里的 30080 → 1080P喵～
const BILI_QUALITY = {
  16: '360P', 32: '480P', 64: '720P', 74: '720P60', 80: '1080P', 112: '1080P+',
  116: '1080P60', 120: '4K', 125: 'HDR', 126: '杜比视界', 127: '8K', 66: '720P', 77: '1080P',
};
const BILI_AUDIO = new Set([30216, 30232, 30280, 30250, 30251]);

/** 分段流（.m4s）是画面还是声音、什么清晰度；认不出来返回 null 喵～ */
export function dashInfo(url, contentType = '') {
  let path = url;
  try {
    path = new URL(url).pathname;
  } catch (_) {}
  const m = /-(\d{5,6})\.m4s$/i.exec(path);
  const id = m ? Number(m[1]) : 0;
  if (BILI_AUDIO.has(id) || /^audio\//i.test(contentType)) return { role: 'audio' };
  if (id >= 30000 && id < 31000) return { role: 'video', label: BILI_QUALITY[id % 1000] || '' };
  if (id >= 100000 && id < 101000) return { role: 'video', label: '' }; // HEVC / AV1 编码喵～
  if (/^video\//i.test(contentType)) return { role: 'video', label: '' };
  return null;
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
