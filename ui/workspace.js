// 工作窗口：左栏页面切换、历史记录（分类、搜索、回收站）、资料面板、分类规则。
// 与 chat.html 共用对话区；地址带 #workspace 时启用。
(() => {
  if (location.hash !== '#workspace') return;
  document.body.classList.add('workspace');
  let items = [], trash = [], categories = [], current = '', showTrash = false, enabled = true;
  const closed = new Set();
  const el = (tag, cls, text) => {
    const e = document.createElement(tag);
    if (cls) e.className = cls;
    if (text !== undefined) e.textContent = text;
    return e;
  };
  const day = t => t.slice(0, 8) === new Date().toLocaleDateString('sv').replaceAll('-', '')
    ? t.slice(8, 10) + ':' + t.slice(10, 12) : +t.slice(4, 6) + '/' + +t.slice(6, 8);

  function menu(x, y, entries) {
    $('menu')?.remove();
    const m = el('div'); m.id = 'menu';
    for (const [label, run] of entries) {
      if (!run) { m.append(el('div', 'caption', label)); continue; }
      const b = el('button', '', label);
      b.onclick = () => { m.remove(); run(); };
      m.append(b);
    }
    document.body.append(m);
    m.style.left = Math.min(x, innerWidth - m.offsetWidth - 8) + 'px';
    m.style.top = Math.min(y, innerHeight - m.offsetHeight - 8) + 'px';
  }
  document.addEventListener('mousedown', e => { if (!e.target.closest('#menu')) $('menu')?.remove(); });

  window.contextMenu = menu;

  // ---- 左栏页面：“对话”是本页内容，其它页由各自的脚本用 addPage 按引入顺序加进来 ----
  const pages = new Map([['chat', {}]]);
  function showPage(id) {
    if (!pages.has(id)) id = 'chat';
    for (const [key, p] of pages) if (p.element) p.element.hidden = key !== id;
    for (const e of document.querySelectorAll('[data-chat]')) e.hidden = id !== 'chat';
    const nav = id === 'chat' ? (window.mode || 'chat') : id;
    for (const b of document.querySelectorAll('#ribbon [data-nav]')) b.classList.toggle('on', b.dataset.nav === nav);
    $('menu')?.remove();
    pages.get(id).onShow?.();
  }
  window.showPage = showPage;
  window.addPage = (id, label, onShow, ico) => {
    const section = el('section', 'page scroll');
    section.dataset.page = id;
    section.hidden = true;
    document.querySelector('.shell').append(section);
    const b = el('button');
    b.innerHTML = icon(ico || 'note', 20) + '<span></span>';
    b.lastChild.textContent = label;
    b.dataset.nav = id;
    b.onclick = () => showPage(id);
    $('nav-settings').before(b);
    pages.set(id, { element: section, onShow });
    return section;
  };
  // 对话 / 工作共用对话页：点另一个模式就让宿主换成新对话
  for (const kind of ['chat', 'work']) {
    document.querySelector(`[data-nav=${kind}]`).onclick = () => {
      if ((window.mode || 'chat') !== kind && !busy) host.send('mode', { kind });
      showPage('chat');
    };
  }
  // 拖文件进来是要聊它：回到对话页
  document.addEventListener('dragenter', e => { if (e.dataTransfer?.types.includes('Files')) showPage('chat'); });

  function row(item) {
    const r = el('div', 'item' + (item.id === current ? ' on' : ''));
    r.dataset.id = item.id;
    r.tabIndex = 0;
    r.append(el('span', 'name', item.title || '（无标题）'), el('span', 'when', day(showTrash ? item.deleted : item.updated)));
    const actions = (x, y) => menu(x, y, showTrash
      ? [['恢复', () => host.send('restore', { id: item.id })],
         ['彻底删除', () => { if (confirm('彻底删除后无法恢复，确定吗？')) host.send('remove', { id: item.id }); }]]
      : [['删除（进回收站）', () => host.send('trash', { id: item.id })],
         ['重新自动分类', () => host.send('reclassify', { id: item.id })],
         ['移到类别'],
         ...categories.map(c => [(c === item.category ? '✓ ' : '　') + c, () => host.send('category', { id: item.id, category: c })])]);
    const more = el('button', 'more', '⋯');
    more.title = '更多操作';
    more.onclick = e => { e.stopPropagation(); const b = more.getBoundingClientRect(); actions(b.left, b.bottom); };
    r.append(more);
    r.oncontextmenu = e => { e.preventDefault(); actions(e.clientX, e.clientY); };
    r.onclick = () => { if (!showTrash && !busy) host.send('open', { id: item.id }); };
    r.onkeydown = e => { if (e.key === 'Enter') r.onclick(); };
    return r;
  }

  function render() {
    const q = $('search').value.trim().toLowerCase();
    const match = i => !q || (i.title + ' ' + i.text).toLowerCase().includes(q);
    const box = $('history');
    box.replaceChildren();
    $('trash').textContent = showTrash ? '‹ 返回历史记录' : '🗑 回收站' + (trash.length ? '（' + trash.length + '）' : '');
    if (!enabled) { box.append(el('div', 'hint', '历史记录已关闭（actions.ini 的 SaveHistory）')); return; }
    if (showTrash) {
      box.append(el('div', 'hint', '删除的对话保留 30 天。翻译对话也在这里'));
      box.append(...trash.filter(match).map(row));
      return;
    }
    const groups = new Map([...categories, '待分类'].map(c => [c, []]));
    for (const i of items.filter(match)) {
      const c = !i.category ? '待分类' : groups.has(i.category) ? i.category : '其他';
      groups.get(c).push(i);
    }
    for (const [name, list] of groups) {
      if (!list.length) continue;
      const head = el('button', 'group');
      const open = q || !closed.has(name);
      head.append(el('span', '', (open ? '▾ ' : '▸ ') + name), el('em', '', list.length));
      head.onclick = () => { closed.has(name) ? closed.delete(name) : closed.add(name); render(); };
      box.append(head);
      if (open) box.append(...list.map(row));
    }
    if (!box.children.length) box.append(el('div', 'hint', q ? '没有匹配的对话' : '还没有历史记录'));
  }

  // 右侧面板：本对话引用过的内容和拖入的文件
  window.refreshPanel = () => {
    const list = $('materials');
    const found = [];
    for (const c of log.querySelectorAll('.context')) found.push(['引用的内容', c.textContent.replace(/^引用的内容 · /, '')]);
    for (const c of log.querySelectorAll('.user .chip .n')) found.push(['文件', c.textContent]);
    list.replaceChildren(...found.map(([kind, text]) => {
      const d = el('div', 'material');
      d.append(el('small', '', kind), el('div', '', text.slice(0, 160)));
      return d;
    }));
    if (!found.length) list.append(el('div', 'hint', '把文件拖进对话区，或在小窗里带着选中内容展开，会列在这里'));
    $('handle').textContent = $('panel').classList.contains('open') ? '收起 ›' : '‹ 资料' + (found.length ? ' ' + found.length : '');
  };
  $('handle').onclick = () => { $('panel').classList.toggle('open'); refreshPanel(); };

  // ---- 分类规则 ----
  let saved = '';
  const rules = $('rules');
  function showDiff(before, after) {
    const a = before.split(/\r?\n/), b = after.split(/\r?\n/);
    const removed = a.filter(l => l.trim() && !b.includes(l)), added = b.filter(l => l.trim() && !a.includes(l));
    $('diff').replaceChildren(...removed.map(l => el('div', 'del', '− ' + l)), ...added.map(l => el('div', 'add', '+ ' + l)));
    if (!removed.length && !added.length) $('diff').append(el('div', 'hint', '和已保存的规则一致'));
  }
  $('edit-rules').onclick = () => host.send('rules');
  $('rules-close').onclick = () => { rules.hidden = true; };
  $('rules-text').oninput = () => showDiff(saved, $('rules-text').value);
  $('rules-ask').onclick = () => {
    const instruction = $('rules-want').value.trim();
    if (!instruction) return;
    $('rules-ask').disabled = true;
    $('rules-msg').textContent = 'AI 修改中…';
    host.send('rulesDraft', { instruction, text: $('rules-text').value });
  };
  $('rules-save').onclick = () => host.send('rulesSave', { text: $('rules-text').value });

  $('new-chat').onclick = () => { if (!busy) host.send('new'); };
  $('search').oninput = render;
  $('trash').onclick = () => { showTrash = !showTrash; render(); };
  $('nav-settings').onclick = () => host.send('openSettings');

  host.on(m => {
    if (m.type === 'page') showPage(m.page);
    else if (m.type === 'mode') showPage('chat');
    else if (m.type === 'load') showPage('chat');
    else if (m.type === 'list') {
      ({ items, trash, categories, current } = m);
      enabled = !!m.enabled;
      render();
    } else if (m.type === 'rules') {
      saved = m.text;
      $('rules-text').value = m.text; $('rules-want').value = ''; $('rules-msg').textContent = '';
      $('rules-ask').disabled = false;
      showDiff(saved, saved);
      rules.hidden = false;
    } else if (m.type === 'rulesDraft') {
      $('rules-ask').disabled = false;
      $('rules-msg').textContent = m.ok ? '看一下改动，确认后点保存' : m.error;
      if (m.ok) { $('rules-text').value = m.text; showDiff(saved, m.text); }
    } else if (m.type === 'rulesSaved') {
      if (m.ok) rules.hidden = true;
      else $('rules-msg').textContent = '保存失败：' + m.error;
    }
  });
  refreshPanel();
})();
