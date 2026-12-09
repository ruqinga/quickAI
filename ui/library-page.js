// 工作窗口的“备忘录”页：左边日历和标签筛选，右边记录列表。对应 features/library/Browse.ahk
(() => {
  if (!window.addPage) return;   // 只在工作窗口里
  const page = window.addPage('library', '备忘录', () => list(), 'note');
  page.innerHTML = `
    <aside class="lib-side scroll">
      <input type="text" data-q placeholder="搜索备忘录…" aria-label="搜索备忘录" spellcheck="false">
      <div class="cal" data-cal></div>
      <div class="sub">标签</div>
      <div class="cloud" data-tags></div>
    </aside>
    <div class="lib-main scroll">
      <div class="sec-head bar"><div><h2>备忘录</h2><p data-count></p></div>
        <button class="btn" data-act="places">存放位置</button><button class="btn" data-act="folder">打开文件夹</button></div>
      <div class="group" data-places hidden>
        <div class="row"><div class="name">记录文件夹<small data-dir></small></div>
          <button class="btn" data-act="pick-notes">更改…</button><button class="btn" data-act="reset-notes">恢复默认</button></div>
        <div class="row"><div class="name">图片文件夹<small data-images></small></div>
          <button class="btn" data-act="pick-images">更改…</button><button class="btn" data-act="reset-images">不留图</button></div>
        <div class="row"><div class="name"><small>换文件夹不会搬动已有的记录和图片</small></div></div>
      </div>
      <div class="chips" data-active hidden aria-live="polite"></div>
      <div data-list></div>
      <div data-note hidden></div>
    </div>`;
  const q = s => page.querySelector(s);
  const $q = q('[data-q]'), $list = q('[data-list]'), $note = q('[data-note]'), $active = q('[data-active]');
  const list = () => host.send('libList', { q: $q.value });
  const today = () => new Date().toLocaleDateString('sv');
  let timer = 0, notes = [], day = '', tag = '', month = today().slice(0, 7);
  $q.oninput = () => { clearTimeout(timer); timer = setTimeout(list, 250); };
  q('[data-act=folder]').onclick = () => host.send('libFolder');
  q('[data-act=places]').onclick = () => { q('[data-places]').hidden = !q('[data-places]').hidden; };
  for (const which of ['notes', 'images']) {
    q('[data-act=pick-' + which + ']').onclick = () => host.send('libPickDir', { which, q: $q.value });
    q('[data-act=reset-' + which + ']').onclick = () => host.send('libResetDir', { which, q: $q.value });
  }

  function el(tag, cls, text) {
    const e = document.createElement(tag);
    if (cls) e.className = cls;
    if (text !== undefined) e.textContent = text;
    return e;
  }
  function button(text, cls, onClick) {
    const b = el('button', cls, text);
    b.type = 'button';
    b.onclick = onClick;
    return b;
  }
  const remove = id => host.send('libDelete', { id, q: $q.value });
  const actions = n => [['打开', () => host.send('libGet', { id: n.id })],
    ['编辑文件', () => host.send('libFile', { id: n.id })],
    ['删除', () => remove(n.id)]];

  // ---- 日历：有记录的日子带点，点一天只看那天，再点取消 ----
  function shift(by) {
    const [y, m] = month.split('-').map(Number);
    month = new Date(y, m - 1 + by, 15).toLocaleDateString('sv').slice(0, 7);
    calendar();
  }
  function calendar() {
    const [y, m] = month.split('-').map(Number);
    const count = new Map();
    for (const n of notes) for (const d of n.days) count.set(d, (count.get(d) || 0) + 1);
    const head = el('div', 'cal-head');
    const prev = button('‹', 'cal-nav', () => shift(-1)), next = button('›', 'cal-nav', () => shift(1));
    prev.setAttribute('aria-label', '上个月');
    next.setAttribute('aria-label', '下个月');
    head.append(prev, el('b', '', y + ' 年 ' + m + ' 月'), next);
    const grid = el('div', 'cal-grid');
    for (const w of '一二三四五六日') grid.append(el('span', 'cal-wd', w));
    const lead = (new Date(y, m - 1, 1).getDay() + 6) % 7;   // 周一开头
    const cells = Math.ceil((lead + new Date(y, m, 0).getDate()) / 7) * 7;
    for (let i = 0; i < cells; i++) {
      const date = new Date(y, m - 1, 1 - lead + i).toLocaleDateString('sv');
      const has = count.get(date) || 0;
      const b = button(String(+date.slice(8)), 'cal-day' + (date.slice(0, 7) !== month ? ' out' : '') + (has ? ' has' : '')
        + (date === today() ? ' today' : '') + (date === day ? ' on' : ''), () => {
          day = day === date ? '' : date;
          if (day) month = day.slice(0, 7);
          render();
        });
      b.dataset.date = date;
      b.setAttribute('aria-label', date + (has ? '，' + has + ' 条' : ''));
      grid.append(b);
    }
    q('[data-cal]').replaceChildren(head, grid);
  }

  function tags() {
    const count = new Map();
    for (const n of notes) for (const t of n.tags) count.set(t, (count.get(t) || 0) + 1);
    const cloud = q('[data-tags]');
    cloud.replaceChildren(...[...count].sort((a, b) => b[1] - a[1]).map(([t, c]) => {
      const b = button(t + ' ' + c, 'pill' + (t === tag ? ' on' : ''), () => { tag = tag === t ? '' : t; render(); });
      b.dataset.tag = t;
      b.setAttribute('aria-pressed', t === tag);
      return b;
    }));
    if (!count.size) cloud.append(el('span', 'hint', '记下内容后这里会出现标签'));
  }

  function card(n) {
    const r = el('div', 'card');
    r.tabIndex = 0;
    r.dataset.record = n.id;
    const head = el('div', 'card-head');
    const more = button('⋯', 'more', e => {
      e.stopPropagation();
      const box = more.getBoundingClientRect();
      window.contextMenu(box.left, box.bottom, actions(n));
    });
    more.title = '更多操作';
    head.append(el('b', '', n.title), el('span', 'tag', n.updated), ...n.tags.map(t => el('span', 'tag', '#' + t)), el('span', 'spacer'), more);
    r.append(head, el('small', '', n.summary));
    r.onclick = () => host.send('libGet', { id: n.id });
    r.onkeydown = e => { if (e.key === 'Enter' && e.target === r) r.onclick(); };
    r.oncontextmenu = e => { e.preventDefault(); window.contextMenu(e.clientX, e.clientY, actions(n)); };
    return r;
  }

  function showList(on) {
    $list.hidden = !on;
    $note.hidden = on;
    if (!on) $active.hidden = true;
  }

  function render() {
    showList(true);
    calendar();
    tags();
    const shown = notes.filter(n => (!day || n.days.includes(day)) && (!tag || n.tags.includes(tag)));
    const filters = [];
    if (day) filters.push(['日期：' + day, () => { day = ''; }]);
    if (tag) filters.push(['标签：#' + tag, () => { tag = ''; }]);
    $active.hidden = !filters.length;
    $active.replaceChildren(el('span', 'hint', '筛出 ' + shown.length + ' 条'),
      ...filters.map(([label, clear]) => button(label + '  ✕', 'pill on', () => { clear(); render(); })));
    if (!shown.length) {
      $list.replaceChildren(el('div', 'empty', notes.length || $q.value ? '没有符合条件的记录'
        : '还没有记录。在聊天或邮件里选中文字，按 Ctrl+Alt+R 记下来'));
      return;
    }
    $list.replaceChildren(...shown.map(card));
  }

  function note(m) {
    const bar = el('div', 'note-bar');
    bar.append(button('← 返回', 'btn', list), el('span', 'spacer'),
      button('编辑文件', 'btn', () => host.send('libFile', { id: m.id })), button('删除', 'btn danger', () => remove(m.id)));
    const parts = [bar, el('h3', '', m.title), el('div', 'tags', m.tags.map(t => '#' + t).join('  ') + '　更新于 ' + m.updated),
      el('div', 'group pad', m.summary)];
    if (m.sources.length) {
      const g = el('div', 'group');
      for (const s of m.sources) {
        const r = el('div', 'row stack');
        r.append(el('small', 'when', s.when), el('div', 'pre', s.text));
        g.append(r);
      }
      parts.push(el('div', 'sub', '来源'), g);
    }
    if (m.history) parts.push(el('div', 'sub', '以前的说法'), el('div', 'group pad', m.history));
    if (m.related.length) parts.push(el('div', 'sub', '相关'), el('div', 'group pad', m.related.join('、')));
    $note.replaceChildren(...parts);
    showList(false);
  }

  host.on(m => {
    if (m.type === 'libNote') { note(m); return; }
    if (m.type !== 'libList') return;
    notes = m.list;
    if (tag && !notes.some(n => n.tags.includes(tag))) tag = '';
    q('[data-count]').textContent = (m.on ? '' : '备忘录已停用（在“插件”页开启）。') + (m.q ? '找到 ' : '共 ') + notes.length + ' 条';
    q('[data-dir]').textContent = m.dir;
    q('[data-images]').textContent = m.imageDir || '不留图，只记文字';
    render();
  });
})();
