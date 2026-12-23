"""The catalogue files: gettext PO, which translation programs such as Poedit open directly.

Only the parts of the format this project uses: comments, references, flags, context, text and
previous text. Plural forms are written inside the text (lines.FIELD).
"""
import re
from dataclasses import dataclass, field

TOKEN = re.compile(r'^(msgctxt|msgid|msgstr)\s+(".*")\s*$')
ESCAPES = {'n': '\n', 't': '\t', '"': '"', '\\': '\\'}


@dataclass
class Entry:
    text: str
    translation: str = ''
    context: str = ''
    notes: list = field(default_factory=list)       # written by translators
    hints: list = field(default_factory=list)       # written by the tool, such as the speaker
    places: list = field(default_factory=list)      # source files
    previous: str = ''                              # the text before it changed
    fuzzy: bool = False                             # the translation needs another look

    @property
    def key(self):
        return key(self.text, self.context)


def key(text, context=''):
    return context+'\x04'+text if context else text


def unquote(token):
    return re.sub(r'\\(.)', lambda m: ESCAPES.get(m[1], m[1]), token[1:-1])


def quote(text):
    return '"'+text.replace('\\', '\\\\').replace('"', '\\"').replace('\n', '\\n').replace(
        '\t', '\\t')+'"'


def parse(source, name='catalogue'):
    """Entries of a PO file, without its header. ValueError names the line of a mistake."""
    entries, entry, last, started = [], Entry(''), None, False

    def close():
        nonlocal entry, last, started
        if started and entry.text:
            entries.append(entry)
        entry, last, started = Entry(''), None, False

    for at, raw in enumerate(source.splitlines(), 1):
        line = raw.strip()
        if not line:
            close()
        elif line.startswith('#'):
            if last == 'translation':
                close()
            mark, rest = line[:2], line[2:].strip()
            if mark == '#~':
                continue
            if mark == '#.':
                entry.hints.append(rest)
            elif mark == '#:':
                entry.places += rest.split()
            elif mark == '#,':
                entry.fuzzy = 'fuzzy' in rest
            elif mark == '#|':
                entry.previous = unquote(rest.partition(' ')[2])
            else:
                entry.notes.append(line[1:].strip())
        elif line.startswith('"') and line.endswith('"') and last:
            setattr(entry, last, getattr(entry, last)+unquote(line))
        else:
            found = TOKEN.match(line)
            if not found:
                raise ValueError(f'{name}, line {at}: cannot read {line!r}')
            if last == 'translation':
                close()
            last = {'msgctxt': 'context', 'msgid': 'text', 'msgstr': 'translation'}[found[1]]
            setattr(entry, last, unquote(found[2]))
            started = True
    close()
    return entries


def write(entries, language):
    rows = ['msgid ""', 'msgstr ""', quote('Content-Type: text/plain; charset=UTF-8\n'),
            quote('Language: '+language+'\n'), '']
    for e in entries:
        rows += ['# '+n if n else '#' for n in e.notes]
        rows += ['#. '+h for h in e.hints]
        if e.places:
            rows.append('#: '+' '.join(e.places))
        if e.fuzzy:
            rows.append('#, fuzzy')
        if e.previous:
            rows.append('#| msgid '+quote(e.previous))
        if e.context:
            rows.append('msgctxt '+quote(e.context))
        rows += ['msgid '+quote(e.text), 'msgstr '+quote(e.translation), '']
    return '\n'.join(rows)
