"""Sentences with values, as strings that remember how they were made.

The game compares, stores and sends these like any other string. Only the catalogue looks at the
template inside, to build the same sentence in another language.
"""
import re

# {name} is replaced by a value. {n|ball|balls} chooses a word by the number n.
FIELD = re.compile(r'\{(\w+)((?:\|[^{}|]*)*)\}')
# Chinese characters, and the punctuation written with them.
CJK = re.compile('[\u3000-\u303f\u3400-\u9fff\uff00-\uffef]')
# A text is translated piece by piece, so pieces may be joined with + in any combination. The wide
# space and the dot separate remarks that stand on one line.
BREAK = re.compile('([\n\u3000]+| · )')
SAID = '{speaker}：「{words}」'  # a line of a dialogue


def plural_other(n):
    """One form for every number, as in Chinese or Japanese."""
    return 0


def plural_one(n):
    """Two forms, as in English or German."""
    return 0 if n == 1 else 1


def plural_zero_one(n):
    """Two forms where zero counts as singular, as in French."""
    return 0 if n in (0, 1) else 1


def plural_slavic(n):
    """Three forms, as in Russian or Ukrainian."""
    if n % 10 == 1 and n % 100 != 11:
        return 0
    return 1 if 2 <= n % 10 <= 4 and not 12 <= n % 100 <= 14 else 2


# web/i18n.js has the same rules under the same names.
PLURALS = {'other': plural_other, 'one': plural_one, 'zero_one': plural_zero_one,
           'slavic': plural_slavic}


def number(value):
    try:
        return int(value)
    except (TypeError, ValueError):
        return 0


def fill(template, values, plural=plural_one, show=str):
    """Put the values into a template. An unknown placeholder stays visible."""
    def put(match):
        name, forms = match[1], match[2]
        if name not in values:
            return match[0]
        if forms:
            words = forms[1:].split('|')
            return words[min(plural(number(values[name])), len(words)-1)]
        return show(values[name])
    return FIELD.sub(put, template)


class Name(str):
    """A name chosen by a player. It is never translated, whatever word it happens to be."""
    __slots__ = ()


class Line(str):
    """A finished text in the language it was written in, made of parts.

    A part is a plain string or (template, values, context).
    """
    __slots__ = ('parts', 'shown')

    def __new__(cls, text, parts=()):
        line = super().__new__(cls, text)
        line.parts = tuple(parts) or (text,)
        line.shown = None  # (language, translation) of the last seat that saw it
        return line

    def __reduce__(self):
        return Line, (str(self), self.parts)

    def __deepcopy__(self, memo):
        return self

    def __add__(self, other):
        if not isinstance(other, str):
            return NotImplemented
        return Line(str(self)+str(other), self.parts+parts_of(other))

    def __radd__(self, other):
        return Line(str(other)+str(self), parts_of(other)+self.parts)


def parts_of(text):
    return text.parts if type(text) is Line else (text,)


def say(template, context='', /, **values):
    """A sentence for players: say('{name}听到了动静！', name=FORMS[key]).

    Values are strings, numbers or other lines, and are translated themselves when the catalogue
    knows them. The context tells two meanings of one short word apart.
    """
    return Line(fill(template, values), ((template, values, context),))


def listing(items, mark='、'):
    """Several names in one enumeration: 'a、b、c'."""
    parts, text = [], []
    for item in items:
        if parts:
            parts.append((mark, {}, ''))
            text.append(mark)
        parts.extend(parts_of(item))
        text.append(str(item))
    return Line(''.join(text), parts)


def segments(text):
    """The lines of a text, like splitlines, keeping their templates."""
    if type(text) is not Line:
        return text.split('\n')
    rows = [[]]
    for part in text.parts:
        whole, *rest = part if type(part) is tuple else (part,)
        for n, piece in enumerate(whole.split('\n')):
            if n:
                rows.append([])
            if piece:
                rows[-1].append((piece, *rest) if rest else type(part)(piece))
    return [Line(''.join(fill(p[0], p[1]) if type(p) is tuple else p for p in row), row)
            for row in rows]


def spoken(line):
    """(speaker, words) of one line of a panel, keeping templates. The speaker is '' for a bare
    quotation; None means the line is told, not said.
    """
    parts = [p if type(p) is tuple else (p, {}, '') for p in parts_of(line)]
    if not parts:
        return None
    (first, values, context), speaker = parts[0], ''
    if first == SAID and len(parts) == 1:
        return values['speaker'], values['words']
    head, mark, rest = first.partition('：「')
    if mark:
        speaker = say(head, **values) if FIELD.search(head) else head
    elif line.startswith('「') and line.endswith('」'):
        rest = first[1:]
    else:
        return None
    parts[0] = rest, values, context
    last, *more = parts[-1]
    parts[-1] = last.removesuffix('」'), *more
    parts = [p for p in parts if p[0]]
    if len(parts) == 1 and not parts[0][1] and not parts[0][2]:
        return speaker, parts[0][0]
    return speaker, Line(''.join(fill(p[0], p[1]) for p in parts), parts)


def unquote(text):
    """What is said, without the quotation marks around it. None when it is not one quotation."""
    if not (text.startswith('「') and text.endswith('」')):
        return None
    depth = 0
    for at, ch in enumerate(text):
        depth += (ch == '「')-(ch == '」')
        if not depth and at < len(text)-1:
            return None
    return text[1:-1]


def speech(text):
    """(speaker, words) of a line like 乔叔：「早啊！」, with speaker '' for a bare quotation. None for
    any other text.
    """
    if text.endswith('」'):
        speaker, mark, rest = text.partition('：「')
        if mark and '「' not in speaker:
            words = unquote('「'+rest)
            if words is not None:
                return speaker, words
        words = unquote(text)
        if words is not None:
            return '', words
    return None
