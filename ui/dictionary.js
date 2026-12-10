wireTopBar();
const embedded = location.hash === '#embedded';   // 嵌在翻译窗口的“查词”标签里：顶栏由外层提供，搜索框常开
if (embedded) document.documentElement.classList.add('embedded');
let generation = 0, controller;
const shards = new Map(), onlineCache = new Map(), aiCache = new Map();
let ai = null;   // 正在进行的 AI 解释：{ id, word, text }
const normalize = raw => String(raw || '').trim().toLowerCase().replace(/’/g, "'");
function searchOpen(open) {
  $('searchPanel').hidden = !open;
  $('searchToggle').setAttribute('aria-expanded', String(open));
  if (open) { $('query').focus(); $('query').select(); }
}
$('searchToggle').addEventListener('click', () => searchOpen($('searchPanel').hidden));
$('query').addEventListener('keydown', e => {
  if (e.key === 'Escape' && !embedded) {e.stopPropagation(); searchOpen(false); $('searchToggle').focus();}
});
async function localEntry(word) {
  const letter = word[0];
  if (!shards.has(letter)) {
    const pending = fetch('https://quickai.dict/' + letter + '.json').then(r => {
      if (!r.ok) return {};   // 词典还没有安装：当作没收录，交给 AI 解释
      return r.json();
    }).catch(() => ({})).then(data => {if (!Object.keys(data).length) shards.delete(letter); return data;});
    shards.set(letter, pending);
  }
  const data = await shards.get(letter);
  return Object.prototype.hasOwnProperty.call(data, word) ? data[word] : null;
}
function message(container, text) {
  const p = document.createElement('p'); p.className = 'message'; p.textContent = text; container.replaceChildren(p);
}
function renderSenses(container, text, english = false) {
  const list = document.createElement('ul'); list.className = 'sense-list' + (english ? ' english' : '');
  for (const line of String(text || '').split(/\n/).filter(s => s.trim())) {
    const row = document.createElement('li'); row.className = 'sense';
    // Source dictionaries mix n., vt., a. and unlabelled senses.
    const parts = line.match(/^((?:n|v|vt|vi|adj|adv|a|ad|prep|pron|conj|int|interj|num|art|aux)\.)\s*(.*)$/i);
    if (parts) {const pos = document.createElement('span'); pos.className = 'pos'; pos.textContent = parts[1]; row.append(pos);}
    else row.classList.add('no-pos');
    const content = document.createElement('span'); content.textContent = parts ? parts[2] : line; row.append(content); list.append(row);
  }
  container.replaceChildren(list);
}
async function onlineEnglish(word, id, signal) {
  let data = onlineCache.get(word);
  if (!data) {
    const response = await fetch('https://api.dictionaryapi.dev/api/v2/entries/en/' + encodeURIComponent(word), {signal});
    if (!response.ok) throw new Error('暂无英文补充释义');
    data = await response.json();
    if (!Array.isArray(data)) throw new Error('暂无英文补充释义');
    if (onlineCache.size >= 100) onlineCache.delete(onlineCache.keys().next().value);
    onlineCache.set(word, data);
  }
  if (id !== generation) return;
  if (!$('phonetic').textContent) $('phonetic').textContent = [...new Set(data.flatMap(e => [e.phonetic, ...(e.phonetics || []).map(p => p.text)]).filter(Boolean))].join(' · ');
  const list = document.createElement('ul'); list.className = 'sense-list english';
  for (const entry of data) for (const meaning of entry.meanings || []) for (const def of meaning.definitions || []) {
    const item = document.createElement('li'); item.className = 'sense';
    const pos = document.createElement('span');pos.className='pos';pos.textContent=meaning.partOfSpeech;
    const text = document.createElement('span');text.textContent=def.definition;
    if (def.example) {const example=document.createElement('p');example.className='example';example.textContent=def.example;text.append(example);}
    item.append(pos,text);list.append(item);
  }
  $('meanings').replaceChildren(list);
}
const WORD = /^[a-z]+(?:['-][a-z]+)*$/;
const PHRASE = /^[a-z]+(?:['-][a-z]+)*(?:\s+[a-z]+(?:['-][a-z]+)*){1,5}$/;
function zhHead(isAi) {
  $('zhHead').innerHTML = isAi ? 'AI 释义<span class="ai-tag">AI</span>' : '中文释义<span>CHINESE</span>';
}
// 本地词典没有收录时，请当前 AI 引擎解释（结果缓存，切换到别的词时中止）
function askAi(word, id) {
  zhHead(true);
  if (aiCache.has(word)) { $('chinese').innerHTML = '<div class="ai-text md">' + md(aiCache.get(word)) + '</div>'; return; }
  message($('chinese'), 'AI 解释中…');
  ai = { id, word, text: '' };
  host.send('ai', { id, word, phrase: !WORD.test(word) });
}
function stopAi() { if (ai) { host.send('aiCancel'); ai = null; } }
function onAi(m) {
  if (!ai || m.id !== ai.id) return;
  if (m.type === 'aiDelta') {
    ai.text += m.text;
    $('chinese').innerHTML = '<div class="ai-text md">' + md(ai.text) + '</div>';
    return;
  }
  const word = ai.word; ai = null;
  if (m.ok && m.text) {
    if (aiCache.size >= 200) aiCache.delete(aiCache.keys().next().value);
    aiCache.set(word, m.text);
    $('chinese').innerHTML = '<div class="ai-text md">' + md(m.text) + '</div>';
    $('status').textContent = '本地未收录 · ' + (m.engine || 'AI') + ' 解释';
  } else {
    message($('chinese'), 'AI 解释失败：' + (m.error || '没有返回内容'));
    $('status').textContent = '本地未收录';
  }
}
async function lookup(raw) {
  const word = normalize(raw).replace(/\s+/g, ' ');
  const phrase = PHRASE.test(word);
  if (!WORD.test(word) && !phrase) { $('status').textContent = '请输入英文单词或短语（最多 6 个词）'; return; }
  stopAi();
  const id = ++generation;
  controller?.abort(); controller = new AbortController();
  const request = controller;
  $('query').value = word; $('word').textContent = word;
  $('empty').hidden = true; $('entry').hidden = false;
  $('phonetic').textContent = '';
  zhHead(false); $('enSection').hidden = false;
  message($('chinese'), '正在读取本地词库…'); message($('meanings'), '正在读取…');
  $('status').textContent = '本地查词中…';
  let entry;
  try { entry = await localEntry(word); }
  catch (error) {
    if (id !== generation) return;
    message($('chinese'), '本地词库未能读取，请重启 quickAI 后重试');
    message($('meanings'), ''); $('status').textContent = '词库读取失败'; return;
  }
  if (id !== generation) return;
  if (entry?.p) $('phonetic').textContent = '/' + entry.p.replace(/^\/|\/$/g, '') + '/';
  if (entry?.z) renderSenses($('chinese'), entry.z);
  else askAi(word, id);
  if (phrase && !entry?.e) {   // 短语不查在线英文词典
    $('enSection').hidden = true;
    $('status').textContent = entry ? '本地词典' : '本地未收录 · AI 解释中…';
    return;
  }
  if (entry?.e) renderSenses($('meanings'), entry.e, true);
  else message($('meanings'), '正在查找英文补充释义…');
  $('status').textContent = entry ? '本地词典' : '本地未收录 · AI 解释中…';
  if (!entry?.e) {
    const timeout = setTimeout(() => request.abort(), 8000);
    try {await onlineEnglish(word, id, request.signal);}
    catch (error) {if (id === generation) message($('meanings'), '暂无英文补充释义，中文结果不受影响');}
    finally {clearTimeout(timeout);}
    if (id === generation && entry) $('status').textContent = '本地词典';
  }
}
$('form').addEventListener('submit', e => {e.preventDefault();lookup($('query').value);if (!embedded) searchOpen(false);});
host.on(m => {if (m.type === 'focus') $('query').focus(); else if (m.type === 'lookup') lookup(m.word); else if (m.type === 'aiDelta' || m.type === 'aiDone') onAi(m);});
host.send('ready');
