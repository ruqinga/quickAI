// 资料库在聊天页面上的部分：开关和“参考了哪些记录”。对应 features/library/Recall.ahk
(() => {
  document.head.insertAdjacentHTML('beforeend', `<style>
    .use-library { display: flex; align-items: center; gap: 4px; cursor: pointer; white-space: nowrap; }
    .use-library[hidden] { display: none; }
    .refs { margin: -8px 0 14px; text-align: right; font-size: var(--fs-xs); color: var(--sub); }
    .refs button { border: 0; background: none; color: var(--accent); padding: 0 0 0 8px; font-size: var(--fs-xs); }
  </style>`);
  const label = document.createElement('label');
  label.className = 'use-library';
  label.id = 'library';
  label.hidden = true;
  label.title = '提问时先查资料库，把相关记录一起发给 AI';
  label.innerHTML = '<input type="checkbox" id="use-library" checked>资料库';
  $('snip').before(label);
  window.sendExtras.push(() => ({ library: !label.hidden && $('use-library').checked ? 1 : 0 }));

  host.on(m => {
    if (m.type === 'library') {
      label.hidden = !m.on;
    } else if (m.type === 'refs') {
      const asked = [...$('log').querySelectorAll('.user')].pop();
      const box = document.createElement('div');
      box.className = 'refs';
      box.textContent = '📚 参考了资料库：';
      m.titles.forEach((t, i) => {
        const b = document.createElement('button');
        b.textContent = t;
        b.title = '打开这条记录';
        b.onclick = () => host.send('openNote', { i: i + 1 });
        box.append(b);
      });
      asked?.after(box);
      reportSize();
    }
  });
})();
