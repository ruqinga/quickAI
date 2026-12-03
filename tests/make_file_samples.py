# 生成拖入文件测试用的样例：docx / xlsx / pptx / pdf / GBK 文本 / 二进制，写到 tests/samples/files/
import os, sys, zipfile

out = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'samples', 'files')
os.makedirs(out, exist_ok=True)
W = 'xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"'
A = 'xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main"'
S = 'xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"'


def z(name, files):
    with zipfile.ZipFile(os.path.join(out, name), 'w', zipfile.ZIP_DEFLATED) as f:
        for k, v in files.items():
            f.writestr(k, v)


z('报告.docx', {'word/document.xml': f'<?xml version="1.0" encoding="UTF-8"?><w:document {W}><w:body>'
    '<w:p><w:r><w:t>实验结论：处理之后</w:t></w:r><w:r><w:t xml:space="preserve"> 指标下降 40%。</w:t></w:r></w:p>'
    '<w:p><w:r><w:t>第二段</w:t><w:tab/><w:t>带制表符</w:t></w:r></w:p></w:body></w:document>'})
z('数据.xlsx', {
    'xl/workbook.xml': f'<workbook {S} xmlns:r="r"><sheets><sheet name="结果" sheetId="1"/></sheets></workbook>',
    'xl/sharedStrings.xml': f'<sst {S}><si><t>项目</t></si><si><t>倍数</t></si><si><t>甲</t></si></sst>',
    'xl/worksheets/sheet1.xml': f'<worksheet {S}><sheetData><row r="1"><c r="A1" t="s"><v>0</v></c><c r="B1" t="s"><v>1</v></c></row>'
        '<row r="2"><c r="A2" t="s"><v>2</v></c><c r="B2"><v>2.5</v></c></row></sheetData></worksheet>'})
z('幻灯片.pptx', {
    'ppt/slides/slide1.xml': f'<p:sld {A}><p:cSld><p:spTree><p:sp><p:txBody><a:p><a:r><a:t>标题页</a:t></a:r></a:p></p:txBody></p:sp></p:spTree></p:cSld></p:sld>',
    'ppt/slides/slide2.xml': f'<p:sld {A}><p:cSld><p:spTree><p:sp><p:txBody><a:p><a:r><a:t>要点一</a:t></a:r></a:p><a:p><a:r><a:t>要点二</a:t></a:r></a:p></p:txBody></p:sp></p:spTree></p:cSld></p:sld>'})

# 最小 PDF：一页，Helvetica 文字
content = b'BT /F1 18 Tf 72 720 Td (quickAI sample PDF test) Tj 0 -30 Td (Second line of text) Tj ET'
objs = [b'<< /Type /Catalog /Pages 2 0 R >>', b'<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
        b'<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Contents 4 0 R /Resources << /Font << /F1 5 0 R >> >> >>',
        b'<< /Length ' + str(len(content)).encode() + b' >>\nstream\n' + content + b'\nendstream',
        b'<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>']
pdf = b'%PDF-1.4\n'
offs = []
for i, o in enumerate(objs, 1):
    offs.append(len(pdf))
    pdf += str(i).encode() + b' 0 obj\n' + o + b'\nendobj\n'
xref = len(pdf)
pdf += b'xref\n0 ' + str(len(objs) + 1).encode() + b'\n0000000000 65535 f \n'
for o in offs:
    pdf += b'%010d 00000 n \n' % o
pdf += b'trailer\n<< /Size ' + str(len(objs) + 1).encode() + b' /Root 1 0 R >>\nstartxref\n' + str(xref).encode() + b'\n%%EOF\n'
open(os.path.join(out, 'paper.pdf'), 'wb').write(pdf)

open(os.path.join(out, 'gbk笔记.txt'), 'wb').write('这是 GBK 编码的笔记：示例内容'.encode('gbk'))
open(os.path.join(out, 'code.py'), 'w', encoding='utf-8').write('def f(x):\n    return x * 2  # 中文注释\n')
open(os.path.join(out, 'blob.bin'), 'wb').write(bytes(range(256)) * 4)
print('\n'.join(sorted(os.listdir(out))))
