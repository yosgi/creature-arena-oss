"""Strings of a JavaScript module and how each is used, for translations.py.

A small reader of tokens, not of the grammar: it knows comments, strings, nested templates and
regular expressions, and which call or list a string stands in.
"""
from dataclasses import dataclass, field
import re

ESCAPE = re.compile(r'\\(?:u([0-9a-fA-F]{4})|x([0-9a-fA-F]{2})|(.))', re.S)
LETTERS = {'n': '\n', 't': '\t', 'r': '\r', '\n': ''}
WORD = re.compile(r'[\w$]+')
MARK = re.compile(r'===|!==|==|!=|=>|\?\.|[^\s\w]')
# After these a slash begins a regular expression.
BEFORE_REGEX = {'', '(', ',', '=', ':', '[', '!', '&', '|', '?', '{', '}', ';', '=>', 'return',
                'case', '===', '!==', '+'}
COMPARED = {'===', '!==', '==', '!=', 'case'}
# Methods whose first argument is looked for in an id, never shown.
LOOKUPS = {'includes', 'startsWith', 'endsWith', 'indexOf', 'has', 'get', 'split'}


@dataclass
class Text:
    line: int
    start: int
    end: int
    kind: str           # string, or template for the literal text between two values
    text: str
    use: str = 'other'  # text: first argument of tr(); id: compared or a key; other: anything else
    context: str = ''


@dataclass
class Frame:
    name: str           # the called function, or ''
    argument: int = 0
    first: list = field(default_factory=list)


def value(source):
    return ESCAPE.sub(lambda m: chr(int(m[1] or m[2], 16)) if m[1] or m[2]
                      else LETTERS.get(m[3], m[3]), source)


def strings(source):
    """Every string of a module, in order."""
    out, frames, before, before2 = [], [Frame('')], '', ''
    at, line = 0, 1
    # Templates being read: the number of open brackets when each value began.
    templates = []

    def add(kind, start, end, text):
        top = frames[-1]
        found = Text(line, start, end, kind, text)
        after = re.match(r'\s*(===|!==|==|!=|:)?', source[end+(kind == 'string'):])[1] or ''
        if top.name == 'tr' and top.argument == 0:
            found.use = 'text'
            top.first.append(found)
        elif top.name == 'tr' and top.argument == 2:
            found.use = 'id'
            for text in top.first:
                text.context = found.text
        elif (before in COMPARED or after in ('===', '!==', '==', '!=') or top.name in LOOKUPS
              or after == ':' and before in ('{', ',') or before == '[' and before2 not in (
                  '', '(', ',', '=', ':', '[', 'return', '=>', '?', '{')
              and source[end+1:end+2] == ']'):
            found.use = 'id'
        out.append(found)

    def template(start):
        """Read literal text up to the next value or the end of the template."""
        nonlocal at, line, before, before2
        end = start
        while source[end] != '`' and source[end:end+2] != '${':
            end += 2 if source[end] == '\\' else 1
        add('template', start, end, value(source[start:end]))
        line += source.count('\n', start, end)
        if source[end] == '`':
            at, before2, before = end+1, before, '`'
        else:
            frames.append(Frame(''))
            templates.append(len(frames))
            at, before2, before = end+2, before, '('

    while at < len(source):
        ch = source[at]
        if ch.isspace():
            line += ch == '\n'
            at += 1
        elif source.startswith('//', at):
            at = source.find('\n', at) if '\n' in source[at:] else len(source)
        elif source.startswith('/*', at):
            end = source.index('*/', at)+2
            line += source.count('\n', at, end)
            at = end
        elif ch in '\'"':
            end = at+1
            while source[end] != ch:
                end += 2 if source[end] == '\\' else 1
            add('string', at, end, value(source[at+1:end]))
            at, before2, before = end+1, before, 'string'
        elif ch == '`':
            template(at+1)
        elif ch == '/' and before in BEFORE_REGEX:
            end, inside = at+1, False
            while source[end] != '/' or inside:
                inside = source[end] == '[' or inside and source[end] != ']'
                end += 2 if source[end] == '\\' else 1
            at, before2, before = end+1, before, 'regex'
        elif WORD.match(source, at):
            word = WORD.match(source, at)[0]
            at, before2, before = at+len(word), before, word
        else:
            mark = MARK.match(source, at)[0]
            if mark in '([{':
                called = mark == '(' and re.fullmatch(r'[\w$]+', before)
                name = before if called and (before != 'tr' or before2 != '.') else ''
                frames.append(Frame(name))
            elif mark in ')]}':
                if mark == '}' and templates and templates[-1] == len(frames):
                    templates.pop()
                    frames.pop()
                    template(at+1)
                    continue
                if len(frames) > 1:
                    frames.pop()
            elif mark == ',':
                frames[-1].argument += 1
            at, before2, before = at+len(mark), before, mark
    return out
