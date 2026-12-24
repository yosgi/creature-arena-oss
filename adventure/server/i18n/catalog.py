"""The languages of the game and the translation of what a seat receives.

Rules, saves and stories work with the text as it was written. Only the last step before sending
passes through render(), so nothing in the game can depend on a translation.
"""
import csv
from functools import lru_cache
import json
from pathlib import Path
import re

from i18n import po
from i18n.lines import BREAK, CJK, FIELD, PLURALS, SAID, Line, Name, fill, listing, parts_of, say, speech

ROOT = Path(__file__).resolve().parents[2]
FOLDER = ROOT/'i18n'
BATTLE_TABLES = ROOT.parent/'data/i18n'
SOURCE = 'zh'  # most text is written in it; its seats receive the text unchanged

# Names the battles already translate. An earlier kind wins when two share a Chinese name, such as
# 怪力, which is both Machamp and the move Strength.
NAME_KINDS = ('pokemon', 'move', 'type', 'card', 'status', 'role', 'terrain')
# The kinds whose names files in web/ may use with tr(). Creatures and moves reach the browser with
# their names already translated.
PAGE_KINDS = ('type', 'card')

# Fields that hold ids: words the browser compares and translates itself when it shows them.
# frame is a battle packet, whose names come from the referee in the language of the seat.
IDS = frozenset({'sky', 'badges', 'frame'})
# A translated name keeps its original beside it as `who`, so that the browser recognises people
# whatever the language: in objects with one of these fields, and as an extra last item in the
# rows of these lists. The number is the position of the name.
NAMED = ('speaker', 'name', 'title')
NAMED_ROWS = {'people': 1, 'furniture': 0}
NAMED_LISTS = {'keeper': 0, 'leaving': 0}

MEMO = 20000  # translated strings remembered for each language before starting over


@lru_cache(maxsize=1)
def battle_tables():
    """Texts of the battles: {locale: {key: text}}."""
    tables = {}
    for path in sorted(BATTLE_TABLES.glob('*.json')):
        for locale, texts in json.loads(path.read_text(encoding='utf-8')).items():
            tables.setdefault(locale, {}).update(texts)
    return tables


def battle_names(locale):
    """{Chinese name: name in this locale} for each kind in NAME_KINDS."""
    tables = battle_tables()
    chinese, other = tables.get('zh_CN', {}), tables.get(locale, {})
    names = {kind: {} for kind in NAME_KINDS}
    for key, text in chinese.items():
        kind, _, rest = key.partition('.')
        # move.tackle and pokemon.pikachu.stage2 are names; move.tackle.desc is not.
        if (kind in names and key in other and (rest.count('.') == (kind == 'pokemon')
                                                or '@' in rest and not rest.endswith('desc'))):
            names[kind].setdefault(text, other[key])
    return names


@lru_cache(maxsize=None)
def languages():
    """{id: settings} of every folder with a language.json, the source language first."""
    found = {path.parent.name: json.loads(path.read_text(encoding='utf-8'))
             for path in sorted(FOLDER.glob('*/language.json'))}
    return dict(sorted(found.items(), key=lambda item: item[0] != SOURCE))


def pick(wanted):
    """A language this server knows, from what the browser asked for."""
    return wanted if isinstance(wanted, str) and wanted in languages() else SOURCE


def read(language):
    """All entries of a language: {file name: [Entry]}."""
    return {path.name: po.parse(path.read_text(encoding='utf-8'), path.name)
            for path in sorted((FOLDER/language).glob('*.po'))}


def glossary(language):
    """Rows of the agreed names: [{source, translation, note}]."""
    path = FOLDER/language/'glossary.csv'
    if not path.is_file():
        return []
    with path.open(encoding='utf-8', newline='') as rows:
        return list(csv.DictReader(rows))


# The end of a sentence, with the quotation mark that closes it.
SENTENCE = re.compile('(?<=[。！？…])(?![。！？…」])|(?<=」)')


def joined(texts):
    """Sentences one after another. Chinese needs no space between them, other languages do."""
    out = ''
    for text in texts:
        if out and text and out[-1] in '.!?"”)' and (text[0].isalnum() or text[0] in '"“('):
            out += ' '
        out += text
    return out


class Catalog:
    def __init__(self, language, entries, names=None, plural='other'):
        self.language = language
        self.plural = PLURALS[plural]
        self.texts = {e.key: e.translation for e in entries if e.translation and not e.fuzzy}
        self.open = {e.key for e in entries}-self.texts.keys()  # waiting for a translator
        self.names = names or {}
        # Stories written in another language than Chinese. Only sentences: a word may be an id.
        self.foreign = any(' ' in key and not CJK.search(key) for key in self.texts)
        self.memo = {}

    @property
    def empty(self):
        """Nothing to translate into this language: its seats read the source text."""
        return not self.texts and not any(self.names.values())

    def find(self, text, context=''):
        """The translation of one piece, or None."""
        found = self.texts.get(po.key(text, context)) or self.names.get(context, {}).get(text)
        if found or context:
            return found or self.find(text)
        return next((names[text] for names in self.names.values() if text in names), None)

    def piece(self, text, values=None, context=''):
        """One piece without line breaks: a sentence, a name or a line of a dialogue."""
        found = self.find(text, context)
        if found is None:
            said = speech(text)
            if said:
                speaker, words = said
                shown = self.piece(words, values, context)
                if speaker:
                    form = self.find(SAID) or SAID
                    return fill(form, dict(speaker=self.piece(speaker, values), words=shown))
                return fill(self.find('「{words}」') or '「{words}」', dict(words=shown))
            if values is None:
                if po.key(text, context) in self.open:
                    return text
                line = recognise(text)
                return self.line(line) if line else self.sentences(text)
            found = text
        if values is None:
            return found
        return fill(found, values, self.plural, self.show)

    def sentences(self, text):
        """A piece that was put together from several known ones: the longest known run of its
        sentences, then the rest.
        """
        rows = [row for row in SENTENCE.split(text) if row]
        out, at = [], 0
        while at < len(rows):
            for end in range(len(rows), at, -1):
                run = ''.join(rows[at:end])
                found = (self.find(run) or self.quoted(run)) if (at, end) != (0, len(rows)) else None
                if found or end == at+1:
                    line = None if found or len(rows) == 1 else recognise(rows[at])
                    out.append(found or (self.line(line) if line else rows[at]))
                    at = end
                    break
        return joined(out)

    def quoted(self, text):
        """'On the back it says: 「…」' when both parts are known, otherwise None."""
        said = speech(text)
        return self.piece(text) if said and all(self.find(part) for part in said) else None

    def pieces(self, text, values=None, context=''):
        return ''.join(part if at % 2 else self.piece(part, values, context) if part else ''
                       for at, part in enumerate(BREAK.split(text)))

    def show(self, value):
        """A value inside a sentence."""
        return self.render(value) if isinstance(value, str) else str(value)

    def line(self, line):
        if line.shown and line.shown[0] is self:
            return line.shown[1]
        text = joined([self.pieces(*part) if type(part) is tuple else self.render(part)
                       for part in line.parts])
        line.shown = (self, text)
        return text

    def text(self, text):
        """A plain string. Texts without Chinese are ids or need no translation."""
        found = self.memo.get(text)
        if found is None:
            found = (self.pieces(text) if CJK.search(text) or self.foreign and ' ' in text
                     else text)
            if len(self.memo) >= MEMO:
                self.memo.clear()
            self.memo[text] = found
        return found

    def render(self, value):
        """A copy of a message with every text translated."""
        kind = type(value)
        if kind is str:
            if value.isascii() and not self.foreign:
                return value
            return self.memo.get(value) or self.text(value)
        if kind is dict:
            return self.record(value)
        if kind is list or kind is tuple:
            return [x if x is None or type(x) in PLAIN else self.render(x) for x in value]
        if kind is Line:
            return self.line(value)
        return value

    def record(self, value):
        out = {}
        for k, x in value.items():
            if x is None or type(x) in PLAIN or k in IDS:
                out[k] = x
            elif k in NAMED_ROWS and type(x) is list:
                out[k] = [self.row(r, NAMED_ROWS[k]) if type(r) in (list, tuple)
                          else self.render(r) for r in x]
            elif k in NAMED_LISTS and type(x) in (list, tuple):
                out[k] = self.row(x, NAMED_LISTS[k])
            else:
                out[k] = self.render(x)
        for k in NAMED:
            if isinstance(value.get(k), str):
                if out[k] != value[k] and 'who' not in value:
                    out['who'] = str(value[k])
                break
        return out

    def row(self, row, at):
        out = self.render(row)
        return out+[str(row[at])] if len(out) > at and out[at] != row[at] else out


PLAIN = frozenset({int, float, bool})


@lru_cache(maxsize=None)
def catalog(language):
    settings = languages()[language]
    entries = [e for rows in read(language).values() for e in rows]
    # The people and places of the story come before a creature or move that shares their name.
    names = {'glossary': {row['source']: row['translation'] for row in glossary(language)
                          if row['translation']}}
    if language != SOURCE:
        names.update(battle_names(settings['battle']))
    return Catalog(language, entries, names, settings.get('plural', 'other'))


def translate(value, language):
    """A message as a seat with this language should see it. Text without a translation stays as it
    was written.
    """
    found = catalog(language)
    return value if found.empty else found.render(value)


# ---- Texts that lost their template ----

WORD = re.compile('[\u3400-\u9fff]|[^\\W\\d_\u3400-\u9fff]{2,}')  # a character or a word
# A value is a name or a number, at most one sentence.
# No sentence of the game comes near this. Matching a longer one would take seconds.
LONGEST = 300
VALUE = '[^。！？「」\n]+?。?'


@lru_cache(maxsize=1)
def templates():
    """Known sentences with values, the most specific first, to recognise finished texts from saves:
    [(a literal part, pattern, template, context)].
    """
    found = {}
    for language in languages():
        for rows in read(language).values():
            for e in rows:
                if FIELD.search(e.text):
                    found[e.key] = e
    out = []
    for e in found.values():
        literals = FIELD.split(e.text)[::3]
        weight = sum(len(WORD.findall(part)) for part in literals)
        if weight < 2:
            continue  # too general, such as '{a}：{b}'
        pattern, at, seen = '', 0, set()
        for m in FIELD.finditer(e.text):
            pattern += re.escape(e.text[at:m.start()])
            pattern += f'(?P={m[1]})' if m[1] in seen else f'(?P<{m[1]}>{VALUE})'
            seen.add(m[1])
            at = m.end()
        pattern += re.escape(e.text[at:])
        out.append((weight, max(literals, key=len), re.compile(pattern), e.text, e.context))
    return [row[1:] for row in sorted(out, key=lambda row: -row[0])]


COUNTED = re.compile(r'(.+) ×(\d+)')


def enumerated(text):
    """A value such as '金币 ×10、驱兽香囊 ×1' as its parts, so that each is translated by itself."""
    rows = [COUNTED.fullmatch(part) for part in text.split('、')]
    if not all(rows):
        return text
    return listing(say('{item} ×{qty}', item=m[1], qty=m[2]) for m in rows)


def recognise(text, names=()):
    """The line a finished sentence was made from, or None. Values that are one of `names` are
    names of players.
    """
    if len(text) > LONGEST:
        return None
    for literal, pattern, template, context in templates():
        if literal in text:
            match = pattern.fullmatch(text)
            if match:
                values = {k: Name(v) if v in names else enumerated(v) for k, v in match.groupdict().items()}
                return Line(text, ((template, values, context),))
    return None


def by_player(text, names):
    """The line of a dialogue spoken by a player."""
    said = speech(text)
    if said and said[0] in names:
        return say(SAID, speaker=Name(said[0]), words=said[1])
    return None


def recall(value, names=()):
    """Give the texts of a save their templates back, so that they can be shown in any language."""
    if type(value) is str:
        if value in names:
            return Name(value)
        if not CJK.search(value) and ' ' not in value:
            return value
        parts, known = [], False
        for at, piece in enumerate(BREAK.split(value)):
            if not piece:
                continue
            line = None if at % 2 else recognise(piece, names) or by_player(piece, names)
            known = known or line is not None
            parts.extend(parts_of(line if line is not None else piece))
        return Line(value, parts) if known else value
    if type(value) is dict:
        return {k: recall(x, names) for k, x in value.items()}
    if type(value) is list:
        return [recall(x, names) for x in value]
    return value
