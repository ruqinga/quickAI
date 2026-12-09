// 与 AutoHotkey 宿主通信
// 嵌在别的页面里（如翻译窗口里的查词标签）时，发给宿主的消息交给上层页面转发：qa=1 上行，qa=2 下行
const framed = window.parent !== window;
const host = {
  send(type, data = {}) {
    if (framed) parent.postMessage({ qa: 1, msg: { type, ...data } }, '*');
    else window.chrome?.webview?.postMessage({ type, ...data });
  },
  on(fn) {
    const guarded = data => { try { fn(data); } catch (err) { host.send('jserror', { message: String(err && err.stack || err) }); } };
    if (framed) window.addEventListener('message', e => { if (e.data?.qa === 2) guarded(e.data.msg); });
    else window.chrome?.webview?.addEventListener('message', e => guarded(e.data));
  },
};
window.addEventListener('error', e => host.send('jserror', { message: e.message + ' @' + e.lineno }));
// 不接收文件的页面：拖进来时什么都不做（默认行为会让窗口跳去打开那个文件）
window.addEventListener('dragover', e => {
  if (e.defaultPrevented || !e.dataTransfer?.types.includes('Files')) return;
  e.preventDefault(); e.dataTransfer.dropEffect = 'none';
});
window.addEventListener('drop', e => e.preventDefault());
const $ = id => document.getElementById(id);
// 线条图标（24 视口，颜色跟随文字）：对话、工作、翻译/查词、备忘录、插件
const ICONS = {
  chat: '<path d="M4 5.5h16v11H10l-4.5 3.5v-3.5H4z"/><path d="M8 10h8M8 13h5"/>',
  work: '<rect x="3.5" y="4.5" width="17" height="15" rx="2.5"/><path d="M7.5 10l3 2.2-3 2.2M13 15h4"/>',
  translate: '<path d="M4 6h9M8.5 4v2M6 6c.5 3 2.5 5.500 5.500 7M11 6c-.5 3-3 5.500-6.500 7"/><path d="M13 20l3.500-9 3.500 9M14.200 17.500h4.600"/>',
  note: '<path d="M6 3.500h9l3.500 3.500v13.500H6z"/><path d="M14.500 3.500V7.500h4M9 12h6M9 15.500h6"/>',
  gear: '<circle cx="12" cy="12" r="3"/><path d="M12 3.500v2.500M12 18v2.500M3.500 12H6M18 12h2.500M6 6l1.800 1.800M16.200 16.200L18 18M18 6l-1.800 1.800M7.800 16.200L6 18"/>',
  plug: '<path d="M9 3.500v4M15 3.500v4M6.500 7.500h11v3.500a5.500 5.500 0 0 1-11 0zM12 16.500V20.500"/>',
};
const icon = (name, size = 18) => `<svg class="ico" width="${size}" height="${size}" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.700" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">${ICONS[name] || ''}</svg>`;
// 轻提示：可恢复的操作直接执行，用它告诉结果，不弹确认框
function toast(text) {
  document.getElementById('toast')?.remove();
  const t = document.createElement('div');
  t.id = 'toast'; t.setAttribute('role', 'status'); t.textContent = text;
  document.body.append(t);
  setTimeout(() => t.remove(), 3500);
}
host.on(m => { if (m.type === 'toast') toast(m.text); });
const esc = s => String(s ?? '').replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));

// 顶栏：拖动窗口、红绿灯
function wireTopBar() {
  const top = document.querySelector('.top');
  top.addEventListener('mousedown', e => {
    if (e.button === 0 && !e.target.closest('.dots, button')) host.send('drag');
  });
  const [close, min] = document.querySelectorAll('.dots i');
  close.addEventListener('click', () => host.send('close'));
  min.addEventListener('click', () => host.send('minimize'));
  document.addEventListener('keydown', e => { if (e.key === 'Escape') host.send('close'); });
  if (!document.body.dataset.nopin) {
    const pin = document.createElement('button');
    pin.id = 'pin';
    pin.className = 'top-btn';
    pin.textContent = '📌';
    pin.onclick = () => host.send('pin');
    top.querySelector('.brand')?.before(pin);
    host.on(m => {
      if (m.type !== 'pin') return;
      pin.classList.toggle('on', !!m.on);
      pin.setAttribute('aria-pressed', String(!!m.on));
      pin.title = m.on ? '取消置顶' : '置顶窗口';
    });
  }
  document.addEventListener('contextmenu', e => { if (!e.target.closest('.selectable, textarea')) e.preventDefault(); });
}

// 引擎下拉菜单（放在 before 元素前面）：按提供商分组选模型，只影响本窗口
function engineMenu(groups, current, before) {
  if (!groups?.length) return;
  const s = document.createElement('select');
  s.id = 'engine';
  s.title = '本窗口使用的提供商和模型';
  s.setAttribute('aria-label', '提供商和模型');
  s.onchange = () => host.send('engine', { id: s.value });
  fillEngines(s, groups, current);
  before.before(s);
  // 向 API 查到模型清单后刷新
  host.on(m => { if (m.type === 'engines') fillEngines(s, m.engines, m.current); });
}
function fillEngines(s, groups, current) {
  s.replaceChildren(...groups.map(g => {
    const group = document.createElement('optgroup');
    group.label = g.label;
    group.append(...g.models.map(m => new Option(m.label, m.id)));
    return group;
  }));
  s.value = current;
}
function engineBusy(busy) { const s = $('engine'); if (s) s.disabled = busy; }

// 极简 markdown：代码块、行内代码、粗体、斜体、标题、列表、引用
function md(src) {
  const blocks = [];
  let s = String(src ?? '').replace(/\r\n/g, '\n').replace(/```[^\n]*\n([\s\S]*?)```/g, (_, code) => {
    blocks.push('<pre><code>' + esc(code.replace(/\n$/, '')) + '</code></pre>');
    return '\u0000' + (blocks.length - 1) + '\u0000';
  });
  const inline = t => esc(t)
    .replace(/`([^`]+)`/g, '<code>$1</code>')
    .replace(/\*\*([^*]+)\*\*/g, '<strong>$1</strong>')
    .replace(/(^|[^*])\*([^*\n]+)\*/g, '$1<em>$2</em>');
  const out = [];
  for (const para of s.split(/\n{2,}/)) {
    const m = para.match(/^\u0000(\d+)\u0000$/);
    if (m) { out.push(blocks[+m[1]]); continue; }
    // 同一段里可能混着标题、普通行、列表、引用：按连续的同类行分组
    let kind = '', buf = [], ordered = false;
    const flush = () => {
      if (!buf.length) return;
      if (kind === 'li') out.push((ordered ? '<ol>' : '<ul>') + buf.map(l => '<li>' + inline(l) + '</li>').join('') + (ordered ? '</ol>' : '</ul>'));
      else if (kind === 'q') out.push('<blockquote>' + buf.map(inline).join('<br>') + '</blockquote>');
      else out.push('<p>' + buf.map(inline).join('<br>') + '</p>');
      buf = [];
    };
    for (const l of para.split('\n')) {
      let k = 'p', t = l, lm;
      if ((lm = l.match(/^\s*([-*+]|\d+[.)])\s+(.*)$/))) { k = 'li'; t = lm[2]; }
      else if (/^>\s?/.test(l)) { k = 'q'; t = l.replace(/^>\s?/, ''); }
      else if (/^#{1,4}\s/.test(l)) { flush(); kind = ''; out.push('<h3>' + inline(l.replace(/^#{1,4}\s+/, '')) + '</h3>'); continue; }
      if (k !== kind) { flush(); kind = k; if (k === 'li') ordered = /\d/.test(lm[1]); }
      buf.push(t);
    }
    flush();
  }
  return out.join('').replace(/\u0000(\d+)\u0000/g, (_, i) => blocks[+i]);
}

function timer(el, prefix) {
  const t0 = Date.now();
  const tick = () => { el.textContent = prefix + ' ' + Math.floor((Date.now() - t0) / 1000) + ' 秒'; };
  tick();
  const id = setInterval(tick, 1000);
  return () => clearInterval(id);
}

// Native resize handles remain reachable above the WebView content.
document.addEventListener('DOMContentLoaded', () => {
  for (const edge of ['n','s','w','e','nw','ne','sw','se']) {
    const handle = document.createElement('div');
    handle.className = 'resize-handle resize-' + edge;
    handle.addEventListener('mousedown', e => {
      if (e.button !== 0) return;
      e.preventDefault(); e.stopPropagation(); host.send('resize', {edge});
    });
    document.body.append(handle);
  }
});
