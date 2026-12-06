// 后台：记录每个标签页里出现的视频地址，提供右键菜单喵～
import { classify, dashInfo, sendMedia, sendPage } from './shared.js';

const MAX_PER_TAB = 60;

// 每个标签页的媒体列表放在 session 存储里：后台脚本会被浏览器随时休眠，内存里的会丢喵～
async function getMedia(tabId) {
  const key = `tab:${tabId}`;
  const r = await chrome.storage.session.get(key);
  return r[key] || [];
}

async function setMedia(tabId, list) {
  await chrome.storage.session.set({ [`tab:${tabId}`]: list });
  await updateBadge(tabId, visibleCount(list));
}

// 声音流不单独显示（下载画面时自动带上），角标只数能下载的行喵～
const visibleCount = (list) => list.filter((m) => m.role !== 'audio').length;

async function updateBadge(tabId, n) {
  try {
    await chrome.action.setBadgeBackgroundColor({ tabId, color: '#16203A' });
    await chrome.action.setBadgeText({ tabId, text: n ? String(n) : '' });
  } catch (_) {}
}

// 同一个标签页的写入排队，避免同时写把列表覆盖掉喵～
const queues = new Map();
function withTab(tabId, fn) {
  const prev = queues.get(tabId) || Promise.resolve();
  const next = prev.then(fn, fn);
  queues.set(tabId, next.catch(() => {}));
  return next;
}

chrome.webRequest.onHeadersReceived.addListener(
  (d) => {
    if (d.tabId < 0 || d.statusCode >= 400) return;
    const header = (name) =>
      (d.responseHeaders || []).find((h) => h.name.toLowerCase() === name)?.value || '';
    const kind = classify(d.url, header('content-type'));
    if (!kind) return;
    const size = Number(header('content-length')) || 0;
    withTab(d.tabId, async () => {
      const list = await getMedia(d.tabId);
      let tab = null;
      try {
        tab = await chrome.tabs.get(d.tabId);
      } catch (_) {}
      const pageUrl = tab?.url || d.initiator || '';
      const entry = { url: d.url, kind, size, pageUrl, pageTitle: tab?.title || '', time: Date.now() };
      if (kind === '分段') {
        // .m4s：画面和声音是两条流（B站等）。认得出来就按清晰度列出画面，下载时自动配上声音；
        // 认不出来就列一条「整页」，交给程序解析网页喵～
        const info = dashInfo(d.url, header('content-type'));
        // 分段流按范围请求，总大小在 Content-Range 的最后喵～
        const total = Number(/\/(\d+)\s*$/.exec(header('content-range'))?.[1]) || 0;
        if (info) {
          Object.assign(entry, info, { kind: info.role === 'audio' ? '音频' : '视频', size: total });
          entry.key = d.url.split('?')[0];
        } else {
          Object.assign(entry, { kind: '整页', url: pageUrl, size: 0 });
          entry.key = `page:${pageUrl}`;
        }
      } else {
        entry.key = d.url;
      }
      if (list.some((m) => m.key === entry.key)) return;
      list.unshift(entry);
      await setMedia(d.tabId, list.slice(0, MAX_PER_TAB));
    });
  },
  { urls: ['<all_urls>'], types: ['media', 'xmlhttprequest', 'object', 'other'] },
  ['responseHeaders'],
);

// 换页面时清空（单页应用换视频也会改网址）喵～
chrome.tabs.onUpdated.addListener((tabId, info) => {
  if (info.url) withTab(tabId, () => setMedia(tabId, []));
});
chrome.tabs.onRemoved.addListener((tabId) => {
  chrome.storage.session.remove(`tab:${tabId}`);
  queues.delete(tabId);
});

// ── 右键菜单 ──
chrome.runtime.onInstalled.addListener(() => {
  chrome.contextMenus.removeAll(() => {
    chrome.contextMenus.create({ id: 'page', title: '用 XHTI Fetch 下载此页', contexts: ['page'] });
    chrome.contextMenus.create({ id: 'link', title: '用 XHTI Fetch 下载链接', contexts: ['link'] });
    chrome.contextMenus.create({ id: 'media', title: '用 XHTI Fetch 下载', contexts: ['video', 'audio'] });
  });
});

async function flash(tabId, ok) {
  // 没配对或失败时显示「!」，点开插件就能看到原因喵～
  try {
    await chrome.action.setBadgeBackgroundColor({ tabId, color: ok ? '#2E7D57' : '#B4443C' });
    await chrome.action.setBadgeText({ tabId, text: ok ? '✓' : '!' });
    setTimeout(async () => updateBadge(tabId, visibleCount(await getMedia(tabId))), 2000);
  } catch (_) {}
}

chrome.contextMenus.onClicked.addListener(async (info, tab) => {
  const tabId = tab?.id ?? -1;
  try {
    if (info.menuItemId === 'link' && info.linkUrl) {
      await sendPage(info.linkUrl);
    } else if (info.menuItemId === 'media' && info.srcUrl && /^https?:/.test(info.srcUrl)) {
      await sendMedia({
        url: info.srcUrl,
        kind: classify(info.srcUrl) || '视频',
        pageUrl: tab?.url || '',
        pageTitle: tab?.title || '',
      });
    } else {
      // 页面本身，或者是 blob: 这种拿不到地址的视频，就把整页交给程序解析喵～
      await sendPage(info.pageUrl || tab?.url);
    }
    flash(tabId, true);
  } catch (_) {
    flash(tabId, false);
  }
});
