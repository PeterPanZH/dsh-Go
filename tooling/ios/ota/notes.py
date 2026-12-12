#!/usr/bin/env python3
"""Turns a version's Chinese changelog bullets into the install page's list.

Usage: notes.py docs/changelog.md 1.8.3
"""
import html
import re
import sys


def bullets(markdown, version):
    inside = False
    out = []
    for line in markdown.splitlines():
        if line.startswith('## '):
            if inside:
                break
            inside = line.startswith('## %s ' % version)
            continue
        if inside and line.startswith('### ') and out:
            break
        if inside and line.startswith('- '):
            out.append(line[2:].strip())
    return out


def plain(text):
    text = re.sub(r'\[([^\]]+)\]\([^)]*\)', r'\1', text)
    text = text.replace('**', '').replace('`', '')
    return html.escape(text, quote=False)


def main():
    markdown = open(sys.argv[1], encoding='utf-8').read()
    items = bullets(markdown, sys.argv[2])
    if not items:
        raise SystemExit('no changelog bullets for %s' % sys.argv[2])
    for item in items:
        print('        <li>%s</li>' % plain(item))


if __name__ == '__main__':
    main()
