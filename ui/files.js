// 读取拖进窗口的文件（全部在本机页面内完成，不上传、不启动外部程序）：
//   文本 / 代码 / CSV 等 → 直接读出文字（UTF-8，失败再试 GBK）
//   PDF → pdf.js（ui/vendor/pdfjs）提取文字
//   Word / PowerPoint / Excel（docx / pptx / xlsx）→ 解压 zip 读 XML 里的文字
//   图片 → 转成 PNG，作为图片附件
// readDroppedFile(file) → { name, kind: 'text'|'image'|'error', text, b64, note }
const FILE_CHAR_LIMIT = 150000;

async function readDroppedFile(file) {
  const name = file.name || '未命名文件';
  const ext = (name.match(/\.([^.]+)$/)?.[1] || '').toLowerCase();
  try {
    if (file.type.startsWith('image/') || /^(png|jpe?g|gif|bmp|webp)$/.test(ext))
      return { name, kind: 'image', b64: await imageToPng(file) };
    let text;
    if (ext === 'pdf') text = await pdfText(file);
    else if (ext === 'docx') text = await officeText(file, 'docx');
    else if (ext === 'pptx') text = await officeText(file, 'pptx');
    else if (ext === 'xlsx') text = await officeText(file, 'xlsx');
    else if (/^(doc|ppt|xls)$/.test(ext)) throw new Error('旧版 Office 格式（.' + ext + '）读不了，请另存为 .' + ext + 'x 后再拖进来');
    else text = await plainText(file);
    text = String(text || '').replace(/\r\n?/g, '\n').replace(/\n{3,}/g, '\n\n').trim();
    if (!text) throw new Error(ext === 'pdf' ? '这个 PDF 里没有可提取的文字（可能是扫描件，可以截图后提问）' : '文件里没有读到文字');
    let note = '';
    if (text.length > FILE_CHAR_LIMIT) {
      note = '文件较长，只发送了前 ' + FILE_CHAR_LIMIT.toLocaleString() + ' 字（共 ' + text.length.toLocaleString() + ' 字）';
      text = text.slice(0, FILE_CHAR_LIMIT) + '\n…（后面内容已截断）';
    }
    return { name, kind: 'text', text, note };
  } catch (e) {
    return { name, kind: 'error', note: e.message || String(e) };
  }
}

// 纯文本：前 8 KB 里有 NUL 字节就当作二进制文件拒绝
async function plainText(file) {
  if (file.size > 20 * 1024 * 1024) throw new Error('文件太大（超过 20 MB）');
  const buf = new Uint8Array(await file.arrayBuffer());
  if (buf.subarray(0, 8192).includes(0)) throw new Error('不是文本文件，暂时读不了（支持文本、代码、PDF、Word、PowerPoint、Excel、图片）');
  try { return new TextDecoder('utf-8', { fatal: true }).decode(buf); }
  catch { return new TextDecoder('gbk').decode(buf); }
}

let pdfjsLib = null;
async function pdfText(file) {
  if (!pdfjsLib) {
    pdfjsLib = await import('./vendor/pdfjs/pdf.min.mjs');
    pdfjsLib.GlobalWorkerOptions.workerSrc = './vendor/pdfjs/pdf.worker.min.mjs';
  }
  const doc = await pdfjsLib.getDocument({ data: new Uint8Array(await file.arrayBuffer()), isEvalSupported: false }).promise;
  const pages = [];
  let total = 0;
  for (let i = 1; i <= doc.numPages && total < FILE_CHAR_LIMIT * 1.2; i++) {
    const page = await doc.getPage(i);
    const tc = await page.getTextContent();
    let s = '';
    for (const it of tc.items) s += (it.str || '') + (it.hasEOL ? '\n' : '');
    s = s.trim();
    if (s) { pages.push('[第 ' + i + ' 页]\n' + s); total += s.length; }
  }
  await doc.destroy();
  return pages.join('\n\n');
}

// ---- zip（docx / pptx / xlsx）----
async function unzip(file) {
  const buf = new Uint8Array(await file.arrayBuffer());
  const dv = new DataView(buf.buffer);
  let eocd = -1;
  for (let i = buf.length - 22; i >= Math.max(0, buf.length - 65557); i--)
    if (dv.getUint32(i, true) === 0x06054b50) { eocd = i; break; }
  if (eocd < 0) throw new Error('文件已损坏或不是 Office 文档');
  const count = dv.getUint16(eocd + 10, true);
  let p = dv.getUint32(eocd + 16, true);
  const entries = new Map();
  for (let n = 0; n < count; n++) {
    if (dv.getUint32(p, true) !== 0x02014b50) break;
    const method = dv.getUint16(p + 10, true), csize = dv.getUint32(p + 20, true);
    const nlen = dv.getUint16(p + 28, true), xlen = dv.getUint16(p + 30, true), clen = dv.getUint16(p + 32, true);
    const local = dv.getUint32(p + 42, true);
    const name = new TextDecoder().decode(buf.subarray(p + 46, p + 46 + nlen));
    entries.set(name, { method, csize, local });
    p += 46 + nlen + xlen + clen;
  }
  return {
    names: [...entries.keys()],
    async text(name) {
      const e = entries.get(name);
      if (!e) return '';
      const start = e.local + 30 + dv.getUint16(e.local + 26, true) + dv.getUint16(e.local + 28, true);
      const data = buf.subarray(start, start + e.csize);
      if (e.method === 0) return new TextDecoder().decode(data);
      const ds = new Blob([data]).stream().pipeThrough(new DecompressionStream('deflate-raw'));
      return await new Response(ds).text();
    }
  };
}

const xmlDoc = s => new DOMParser().parseFromString(s, 'application/xml');
const byTag = (node, tag) => node.getElementsByTagNameNS('*', tag);

async function officeText(file, kind) {
  const z = await unzip(file);
  if (kind === 'docx') {
    const doc = xmlDoc(await z.text('word/document.xml'));
    const out = [];
    for (const para of byTag(doc, 'p')) {
      let s = '';
      for (const n of para.getElementsByTagName('*')) {
        if (n.localName === 't') s += n.textContent;
        else if (n.localName === 'tab') s += '\t';
        else if (n.localName === 'br') s += '\n';
      }
      out.push(s);
    }
    return out.join('\n');
  }
  if (kind === 'pptx') {
    const slides = z.names.filter(n => /^ppt\/slides\/slide\d+\.xml$/.test(n))
      .sort((a, b) => parseInt(a.match(/\d+/)[0]) - parseInt(b.match(/\d+/)[0]));
    const out = [];
    for (const [i, n] of slides.entries()) {
      const doc = xmlDoc(await z.text(n));
      const paras = [...byTag(doc, 'p')].map(p => [...byTag(p, 't')].map(t => t.textContent).join('')).filter(s => s.trim());
      if (paras.length) out.push('[第 ' + (i + 1) + ' 页幻灯片]\n' + paras.join('\n'));
    }
    return out.join('\n\n');
  }
  // xlsx：每张表输出为制表符分隔的行
  const shared = [];
  if (z.names.includes('xl/sharedStrings.xml'))
    for (const si of byTag(xmlDoc(await z.text('xl/sharedStrings.xml')), 'si'))
      shared.push([...byTag(si, 't')].map(t => t.textContent).join(''));
  const sheetNames = [];
  if (z.names.includes('xl/workbook.xml'))
    for (const s of byTag(xmlDoc(await z.text('xl/workbook.xml')), 'sheet')) sheetNames.push(s.getAttribute('name'));
  const sheets = z.names.filter(n => /^xl\/worksheets\/sheet\d+\.xml$/.test(n))
    .sort((a, b) => parseInt(a.match(/\d+/)[0]) - parseInt(b.match(/\d+/)[0]));
  const out = [];
  for (const [i, n] of sheets.entries()) {
    const doc = xmlDoc(await z.text(n));
    const rows = [];
    for (const row of byTag(doc, 'row')) {
      const cells = [];
      for (const c of byTag(row, 'c')) {
        const t = c.getAttribute('t');
        let v = byTag(c, 'v')[0]?.textContent ?? '';
        if (t === 's') v = shared[+v] ?? '';
        else if (t === 'inlineStr') v = [...byTag(c, 't')].map(x => x.textContent).join('');
        cells.push(v);
      }
      if (cells.some(x => x !== '')) rows.push(cells.join('\t'));
    }
    if (rows.length) out.push('[工作表：' + (sheetNames[i] || (i + 1)) + ']\n' + rows.join('\n'));
  }
  return out.join('\n\n');
}

// 图片 → PNG（最长边不超过 2000 像素，避免附件过大）
async function imageToPng(file) {
  const bmp = await createImageBitmap(file);
  const k = Math.min(1, 2000 / Math.max(bmp.width, bmp.height));
  const c = document.createElement('canvas');
  c.width = Math.round(bmp.width * k); c.height = Math.round(bmp.height * k);
  c.getContext('2d').drawImage(bmp, 0, 0, c.width, c.height);
  return c.toDataURL('image/png').split(',')[1];
}

// 拖进来的文件在本机的路径：只有宿主（AutoHotkey）能取到，问它要
let pathSeq = 0;
const pathWaiters = new Map();
function lookupPaths(list) {
  const view = window.chrome?.webview;
  if (!view?.postMessageWithAdditionalObjects) return Promise.resolve([]);
  const id = ++pathSeq;
  return new Promise(resolve => {
    pathWaiters.set(id, resolve);
    view.postMessageWithAdditionalObjects({ type: 'paths', id }, list);
    setTimeout(() => { if (pathWaiters.delete(id)) resolve([]); }, 3000);
  });
}
host.on(m => {
  if (m.type !== 'paths') return;
  pathWaiters.get(m.id)?.(m.items);
  pathWaiters.delete(m.id);
});

// 整个页面接收拖入的文件
function wireDrop(overlay, onFiles) {
  let depth = 0;
  const hasFiles = e => [...(e.dataTransfer?.types || [])].includes('Files');
  document.addEventListener('dragenter', e => { if (!hasFiles(e)) return; e.preventDefault(); depth++; overlay.hidden = false; });
  document.addEventListener('dragover', e => { if (!hasFiles(e)) return; e.preventDefault(); e.dataTransfer.dropEffect = 'copy'; });
  document.addEventListener('dragleave', e => { if (!hasFiles(e)) return; if (--depth <= 0) { depth = 0; overlay.hidden = true; } });
  document.addEventListener('drop', e => {
    e.preventDefault(); depth = 0; overlay.hidden = true;
    if (e.dataTransfer?.files?.length) onFiles([...e.dataTransfer.files]);
  });
}

// 把文件内容和问题拼成一条消息
function composeWithFiles(files, question) {
  const q = question || '请阅读这些文件，概括主要内容和要点。';
  let s = '下面是我提供的 ' + files.length + ' 个文件，请基于文件内容回答后面的问题。\n\n';
  const attr = v => String(v).replace(/"/g, "'");
  for (const f of files)
    s += '<file name="' + attr(f.name) + '"' + (f.short ? ' path="' + attr(f.short) + '"' : '') + '>\n' + f.text + '\n</file>\n\n';
  return s + '问题：' + q;
}
