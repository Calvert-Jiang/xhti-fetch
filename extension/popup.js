import { findApp, sendMedia, sendPage, syncLogin } from './shared.js';

const $ = (id) => document.getElementById(id);

function toast(text, err = false) {
  const t = $('toast');
  t.textContent = text;
  t.className = err ? 'toast err' : 'toast';
  t.hidden = false;
  clearTimeout(toast.timer);
  toast.timer = setTimeout(() => (t.hidden = true), 2200);
}

function formatSize(n) {
  if (!n) return '';
  if (n < 1024 * 1024) return `${Math.max(1, Math.round(n / 1024))} KB`;
  return `${(n / 1024 / 1024).toFixed(n < 100 * 1024 * 1024 ? 1 : 0)} MB`;
}

function shortName(url) {
  try {
    const u = new URL(url);
    return decodeURIComponent(u.pathname.split('/').filter(Boolean).pop() || u.hostname);
  } catch (_) {
    return url;
  }
}

async function run(button, fn, done) {
  button.disabled = true;
  try {
    await fn();
    toast(done);
  } catch (e) {
    toast(e.message || String(e), true);
  } finally {
    button.disabled = false;
  }
}

async function main() {
  const [tab] = await chrome.tabs.query({ active: true, currentWindow: true });
  const isWeb = tab && /^https?:/.test(tab.url || '');

  const port = await findApp();
  $('status').classList.toggle('on', !!port);
  $('status').title = port ? '已连接' : '未连接';
  if (!port) {
    $('offline').hidden = false;
    $('main').hidden = true;
    return;
  }

  $('title').textContent = isWeb ? tab.title || tab.url : '这个页面不能下载';
  $('download').disabled = !isWeb;
  $('login').disabled = !isWeb;

  $('download').onclick = () => run($('download'), () => sendPage(tab.url), '已添加');
  $('login').onclick = () =>
    run($('login'), async () => {
      const r = await syncLogin(tab.url);
      $('login').textContent = '已同步';
      return r;
    }, '登录已同步');

  if (!tab) return;
  const key = `tab:${tab.id}`;
  const list = (await chrome.storage.session.get(key))[key] || [];
  $('mediaHead').hidden = list.length === 0;
  const ul = $('media');
  for (const m of list) {
    const li = document.createElement('li');
    li.title = m.url;

    const kind = document.createElement('span');
    kind.className = m.kind === '分段' ? 'kind seg' : 'kind';
    kind.textContent = m.kind;

    const name = document.createElement('span');
    name.className = 'name';
    name.textContent = shortName(m.url);

    const size = document.createElement('span');
    size.className = 'size';
    size.textContent = formatSize(m.size);

    const get = document.createElement('button');
    get.className = 'get';
    get.textContent = '下载';
    get.onclick = () => run(get, () => sendMedia(m), '已添加');

    li.append(kind, name, size, get);
    ul.append(li);
  }
}

main();
