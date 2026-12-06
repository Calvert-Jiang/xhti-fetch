import { confirmPair, findApp, pendingPair, sendMedia, sendPage, startPair, syncLogin } from './shared.js';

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

  const app = await findApp();
  $('status').classList.toggle('on', !!app?.paired);
  $('status').title = app?.paired ? '已连接' : '未连接';
  $('offline').hidden = !!app && !app.old;
  if (app?.old) $('offlineText').textContent = `XHTI Fetch ${app.version} 版本过旧，请更新至最新版本`;
  $('pair').hidden = !app || app.old || app.paired;
  $('main').hidden = !app?.paired;
  if (!app || app.old) return;
  if (!app.paired) {
    setupPair();
    return;
  }

  $('title').textContent = isWeb ? tab.title || tab.url : '当前页面无法下载';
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
  const all = (await chrome.storage.session.get(key))[key] || [];
  // 声音流配给画面一起下（取最新、最大的那条），不单独列出喵～
  const audio = all
    .filter((m) => m.role === 'audio')
    .sort((a, b) => (b.size || 0) - (a.size || 0) || b.time - a.time)[0] || null;
  const list = all.filter((m) => m.role !== 'audio');
  $('mediaHead').hidden = list.length === 0;
  const ul = $('media');
  for (const m of list) {
    const pair = m.role === 'video' ? audio : null;
    const li = document.createElement('li');
    li.title = m.url;

    const kind = document.createElement('span');
    kind.className = m.kind === '整页' ? 'kind page' : 'kind';
    kind.textContent = m.kind;

    const name = document.createElement('span');
    name.className = 'name';
    name.textContent =
      m.kind === '整页' || m.role === 'video' ? m.pageTitle || shortName(m.url) : shortName(m.url);
    if (m.label) {
      const q = document.createElement('span');
      q.className = 'quality';
      q.textContent = m.label;
      name.prepend(q);
    }

    const size = document.createElement('span');
    size.className = 'size';
    size.textContent = formatSize((m.size || 0) + (pair?.size || 0));

    const get = document.createElement('button');
    get.className = 'get';
    get.textContent = '下载';
    get.onclick = () => run(get, () => (m.kind === '整页' ? sendPage(m.url) : sendMedia(m, pair)), '已添加');

    li.append(kind, name, size, get);
    ul.append(li);
  }
}

// 配对：点「配对」→ XHTI Fetch 弹出 6 位配对码 → 在这里输入喵～
// 切到程序看配对码时这个弹窗会被浏览器关掉，再点开插件会直接回到输入框喵～
async function setupPair() {
  const showInput = () => {
    $('pairText').textContent = '请输入 XHTI Fetch 中显示的配对码';
    $('pairBtn').hidden = true;
    $('codeForm').hidden = false;
    $('code').focus();
  };
  const request = async () => {
    $('pairBtn').disabled = $('restart').disabled = true;
    try {
      await startPair();
      $('code').value = '';
      showInput();
    } catch (e) {
      $('pairText').textContent = e.message || String(e);
    } finally {
      $('pairBtn').disabled = $('restart').disabled = false;
    }
  };
  $('pairBtn').onclick = request;
  $('restart').onclick = request;
  $('code').oninput = () => {
    const d = $('code').value.replace(/\D/g, '').slice(0, 6);
    $('code').value = d.length > 3 ? `${d.slice(0, 3)} ${d.slice(3)}` : d;
    $('code').classList.remove('bad');
    if (d.length === 6) $('codeForm').requestSubmit();
  };
  $('codeForm').onsubmit = async (ev) => {
    ev.preventDefault();
    const d = $('code').value.replace(/\D/g, '');
    if (d.length !== 6) return;
    $('confirm').disabled = true;
    try {
      await confirmPair(d);
      location.reload();
    } catch (e) {
      $('code').classList.add('bad');
      $('code').select();
      $('pairText').textContent = e.message || String(e);
      if (!(await pendingPair())) {
        $('codeForm').hidden = true;
        $('pairBtn').hidden = false;
      }
    } finally {
      $('confirm').disabled = false;
    }
  };
  if (await pendingPair()) showInput();
}

main();
