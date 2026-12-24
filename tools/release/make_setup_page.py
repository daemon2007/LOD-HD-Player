"""Builds 'Set up the 4K pack.html' (one self-contained file, no scripts, no web fonts, no outside requests) from docs/setup-4k-pack.md.

The markdown is the only source. Supported: headings, paragraphs, quotes, ordered and bullet lists (one level of bullets under a number),
**bold**, *italic*, `code` and bare https links. Usage: python make_setup_page.py [markdown] [html]
"""
import html
import re
import sys
from pathlib import Path

TOOL = Path(__file__).resolve().parent
SOURCE = TOOL.parents[1] / 'docs' / 'setup-4k-pack.md'
TARGET = TOOL / 'Set up the 4K pack.html'

STYLE = ('body{margin:0;background:#090b10;color:#f3f6fa;font:16px/1.55 "Segoe UI","Microsoft YaHei UI","Microsoft JhengHei UI",sans-serif}'
         'main{max-width:46em;margin:0 auto;padding:2em 1.2em 4em}h1{font-size:1.9em;margin:.2em 0 .6em}h2{font-size:1.3em;margin:1.8em 0 .5em}'
         'a{color:#ff7a85}code{background:#1c212d;padding:.1em .35em;border-radius:4px;font-family:Consolas,monospace}'
         'blockquote{margin:1.2em 0;padding:.8em 1.1em;background:#141822;border-left:4px solid #f0b955;border-radius:6px}'
         'li{margin:.5em 0}ul{margin:.3em 0}')


def inline(text):
    # Code spans are lifted out first so bold and italic can wrap them ("**a `b` c**").
    codes = []
    def lift(match):
        codes.append('<code>' + html.escape(match.group(1)) + '</code>')
        return '\x00%d\x00' % (len(codes) - 1)
    part = re.sub(r'`([^`]+)`', lift, text)
    part = html.escape(part, quote=False)
    part = re.sub(r'\*\*(.+?)\*\*', r'<strong>\1</strong>', part)
    part = re.sub(r'(?<![\w*])\*(?!\s)([^*]+?)\*(?![\w*])', r'<em>\1</em>', part)
    part = re.sub(r'(https://[^\s<)]+)', lambda m: '<a href="%s">%s</a>' % (m.group(1), m.group(1)), part)
    return re.sub(r'\x00(\d+)\x00', lambda m: codes[int(m.group(1))], part)


def convert(markdown):
    lines = markdown.replace('\r\n', '\n').split('\n')
    body = []
    i = 0
    title = 'Set up the 4K pack'
    while i < len(lines):
        line = lines[i]
        if not line.strip():
            i += 1
        elif line.startswith('# '):
            title = line[2:].strip()
            body.append('<h1>%s</h1>' % inline(title))
            i += 1
        elif line.startswith('## '):
            body.append('<h2>%s</h2>' % inline(line[3:].strip()))
            i += 1
        elif line.startswith('> '):
            quote = []
            while i < len(lines) and lines[i].startswith('> '):
                quote.append(lines[i][2:])
                i += 1
            body.append('<blockquote><p>%s</p></blockquote>' % inline(' '.join(quote)))
        elif re.match(r'\d+\. ', line):
            items = []
            while i < len(lines) and re.match(r'\d+\. ', lines[i]):
                text = re.sub(r'^\d+\. ', '', lines[i])
                i += 1
                subs = []
                while i < len(lines) and re.match(r'\s+- ', lines[i]):
                    subs.append(re.sub(r'^\s+- ', '', lines[i]))
                    i += 1
                item = inline(text)
                if subs:
                    item += '<ul>' + ''.join('<li>%s</li>' % inline(s) for s in subs) + '</ul>'
                items.append('<li>%s</li>' % item)
            body.append('<ol>' + ''.join(items) + '</ol>')
        else:
            paragraph = []
            while i < len(lines) and lines[i].strip() and not lines[i].startswith(('#', '> ')) and not re.match(r'\d+\. ', lines[i]):
                paragraph.append(lines[i].strip())
                i += 1
            body.append('<p>%s</p>' % inline(' '.join(paragraph)))
    return ('<!DOCTYPE html>\n<html lang="en"><head><meta charset="utf-8"><title>%s</title>'
            '<meta name="viewport" content="width=device-width,initial-scale=1"><style>%s</style></head>\n<body><main>\n%s\n</main></body></html>\n'
            % (html.escape(title), STYLE, '\n'.join(body)))


def build(source=SOURCE, target=TARGET):
    data = convert(Path(source).read_text(encoding='utf-8'))
    Path(target).write_bytes(data.encode('utf-8'))
    return data


if __name__ == '__main__':
    build(*(Path(arg) for arg in sys.argv[1:3]))
