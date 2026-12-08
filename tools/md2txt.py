#!/usr/bin/env python3
# Created with Claude Opus 5.5
# Guided by Brett Hallen, Dec 2026
"""Markdown (as docs/ADDENDUM.md uses it) -> plain text for the SD card.

usage: md2txt.py IN.md > OUT.TXT     (make sd adds the CR LF line ends)

Handles what the addendum uses: # / ## / ### headings, paragraphs, '- '
lists, 4-space code blocks (kept as they are), tables (set out in columns),
`code` and **bold** / *italic* marks (dropped), \\| (a plain |), and © (as
(c), so the file is plain ASCII), a \\ ending a line (a line break). Lines
are wrapped at 78 columns.
"""
import re
import sys
import textwrap

WIDTH = 78


def inline(s):
    out = []
    for i, part in enumerate(s.split('`')):
        if i % 2 == 0:
            part = re.sub(r'\*\*(.+?)\*\*', r'\1', part)
            part = re.sub(r'(?<![\w*])\*([^*\s](?:[^*]*?[^*\s])?)\*(?![\w*])', r'\1', part)
        out.append(part.replace('\\|', '|'))
    return ''.join(out)


def split_row(r):
    """Split a table row at | outside `code` (and not \\|)."""
    cells, cur, code, i = [], '', False, 0
    r = r.strip()[1:]
    while i < len(r):
        ch = r[i]
        if ch == '\\' and r[i + 1:i + 2] == '|':
            cur += '\\|'
            i += 2
            continue
        if ch == '`':
            code = not code
        if ch == '|' and not code:
            cells.append(cur)
            cur = ''
        else:
            cur += ch
        i += 1
    return cells


def table(rows):
    cells = [[inline(c.strip()) for c in split_row(r)]
             for r in rows if not re.match(r'^\s*\|[-| ]+\|\s*$', r)]
    n = max(len(r) for r in cells)
    w = [max(len(r[i]) if i < len(r) else 0 for r in cells) for i in range(n)]
    lines = []
    for k, r in enumerate(cells):
        lines.append('  ' + '  '.join(c.ljust(w[i]) for i, c in enumerate(r)).rstrip())
        if k == 0:
            lines.append('  ' + '  '.join('-' * x for x in w))
    return lines


def main():
    src = open(sys.argv[1]).read().splitlines()
    out = []
    i = 0
    while i < len(src):
        line = src[i]
        if not line.strip():
            out.append('')
            i += 1
        elif line.startswith('#'):
            level = len(line) - len(line.lstrip('#'))
            text = inline(line[level:].strip())
            if level == 1:
                out += [text.upper(), '=' * len(text)]
            elif level == 2:
                out += ['', text.upper(), '-' * len(text)]
            else:
                out += [text, '~' * len(text)]
            i += 1
        elif line.startswith('    '):
            while i < len(src) and src[i].startswith('    '):
                out.append(src[i])
                i += 1
        elif line.lstrip().startswith('|'):
            rows = []
            while i < len(src) and src[i].lstrip().startswith('|'):
                rows.append(src[i])
                i += 1
            out += table(rows)
        else:
            para = []
            while i < len(src) and src[i].strip() and not src[i].startswith(('#', '    ', '|')):
                if para and src[i].startswith(('- ', '1. ', '2. ', '3. ')):
                    break
                para.append(src[i].strip())
                i += 1
                if para[-1].endswith('\\'):   # a hard line break
                    para[-1] = para[-1][:-1]
                    break
            text = inline(' '.join(para))
            m = re.match(r'^(- |\d\. )', text)
            if m:
                ind = ' ' * len(m.group(1))
                out += textwrap.wrap(text, WIDTH, subsequent_indent=ind,
                                     break_on_hyphens=False)
            else:
                out += textwrap.wrap(text, WIDTH, break_on_hyphens=False)
    text = '\n'.join(out)
    text = re.sub(r'\n{3,}', '\n\n', text).strip() + '\n'
    text = text.replace('\u00a9', '(c)')   # plain ASCII for the Next
    sys.stdout.write(text)


if __name__ == '__main__':
    main()
