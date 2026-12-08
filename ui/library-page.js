// 设置窗口的“资料库”页。对应 features/library/Browse.ahk
(() => {
  const page = window.addPage('library', '资料库', () => list());
  page.innerHTML = `
    <div class="sec-head bar"><div><h2>资料库</h2><p data-count></p></div><button class="btn" data-act="folder">打开文件夹</button></div>
    <input type="text" data-q placeholder="搜索" aria-label="搜索资料库" spellcheck="false">
    <div data-list></div>
    <div data-note hidden></div>`;
  const $q = page.querySelector('[data-q]'), $list = page.querySelector('[data-list]'), $note = page.querySelector('[data-note]');
  const list = () => host.send('libList', { q: $q.value });
  let timer = 0;
  $q.oninput = () => { clearTimeout(timer); timer = setTimeout(list, 250); };
  page.querySelector('[data-act=folder]').onclick = () => host.send('libFolder');

  function el(tag, cls, text) {
    const e = document.createElement(tag);
    if (cls) e.className = cls;
    if (text !== undefined) e.textContent = text;
    return e;
  }
  function showList(on) {
    $list.hidden = $q.hidden = !on;
    $note.hidden = on;
  }
  function note(m) {
    const bar = el('div', 'note-bar');
    const back = el('button', 'btn', '← 返回'), file = el('button', 'btn', '编辑文件'), del = el('button', 'btn danger', '删除');
    back.onclick = () => { showList(true); list(); };
    file.onclick = () => host.send('libFile', { id: m.id });
    del.onclick = () => { host.send('libDelete', { id: m.id, q: $q.value }); };
    bar.append(back, el('span', 'spacer'), file, del);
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
    showList(true);
    page.querySelector('[data-count]').textContent = (m.on ? '' : '资料库已停用（在“插件”页开启）。') +
      (m.q ? '找到 ' : '共 ') + m.list.length + ' 条 · ' + m.dir;
    if (!m.list.length) {
      $list.replaceChildren(el('div', 'empty', m.q ? '没有找到' : '还没有记录。在聊天或邮件里选中文字，按 Ctrl+Alt+R 存进来'));
      return;
    }
    const g = el('div', 'group');
    for (const n of m.list) {
      const r = el('button', 'row stack item');
      const head = el('div');
      head.append(el('b', '', n.title), el('span', 'tag', n.updated), ...n.tags.map(t => el('span', 'tag', '#' + t)));
      r.append(head, el('small', '', n.summary));
      r.onclick = () => host.send('libGet', { id: n.id });
      g.append(r);
    }
    $list.replaceChildren(g);
  });
})();
