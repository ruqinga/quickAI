// 工作窗口的“插件”页。对应 features/plugins/plugins.ahk
(() => {
  if (!window.addPage) return;   // 只在工作窗口里
  const page = window.addPage('plugins', '插件', () => host.send('pluginsList'), 'plug');
  page.innerHTML = `
    <div class="sec-head bar"><div><h2>插件</h2><p>轮盘上的项目和后台功能。停用后立即生效</p></div>
      <button class="btn" data-act="add">从文件夹安装…</button><button class="btn" data-act="folder">打开插件文件夹</button></div>
    <div class="hint err" data-error></div>
    <div data-list></div>`;
  page.querySelector('[data-act=add]').onclick = () => host.send('pluginAdd');
  page.querySelector('[data-act=folder]').onclick = () => host.send('pluginFolder');
  const GROUPS = [['feature', '功能'], ['module', '已安装 · 轮盘项目'], ['available', '未安装']];

  function el(tag, cls, text) {
    const e = document.createElement(tag);
    if (cls) e.className = cls;
    if (text !== undefined) e.textContent = text;
    return e;
  }
  function button(text, onClick, cls = 'btn') {
    const b = el('button', cls, text);
    b.onclick = onClick;
    return b;
  }
  function row(p) {
    const r = el('div', 'row'), name = el('div', 'name'), title = el('div');
    r.dataset.id = p.id;
    title.append(el('b', '', p.name), el('span', 'tag', p.source), el('span', 'tag state' + (p.state === '运行中' ? ' on' : ''), p.state));
    name.append(title);
    if (p.desc) name.append(el('small', '', p.desc));
    if (p.command) name.append(el('small', 'mono', (p.group === 'module' ? (p.allowed ? '已允许运行：' : '首次运行前会先问你：') : '会运行：') + p.command));
    r.append(name);
    if (p.group === 'available') {
      r.append(button('安装', () => host.send('pluginInstall', { id: p.id }), 'btn primary'));
      return r;
    }
    if (p.open) r.append(button(p.open, () => p.id === 'library' ? window.showPage('library') : host.send('pluginOpen', { id: p.id })));
    if (p.group === 'module') r.append(button('文件', () => host.send('pluginFolder', { id: p.id })));
    if (p.removable) r.append(button('卸载', () => host.send('pluginUninstall', { id: p.id }), 'btn danger'));
    const sw = el('label', 'switch'), box = el('input');
    box.type = 'checkbox';
    box.checked = !!p.enabled;
    box.setAttribute('aria-label', '启用 ' + p.name);
    box.onchange = () => host.send('pluginToggle', { id: p.id, on: box.checked ? 1 : 0 });
    sw.append(box, el('i'));
    r.append(sw);
    return r;
  }
  host.on(m => {
    if (m.type !== 'plugins') return;
    page.querySelector('[data-error]').textContent = m.error || '';
    const parts = [];
    for (const [key, label] of GROUPS) {
      const items = m.list.filter(p => p.group === key);
      if (!items.length) continue;
      const group = el('div', 'group');
      group.append(...items.map(row));
      parts.push(el('div', 'sub', label), group);
    }
    page.querySelector('[data-list]').replaceChildren(...parts);
  });
})();
