"""The translation catalogues: find the texts of the game, keep the files in step, check them.

    python3 adventure/tools/translations.py sync     write new and changed texts into the files
    python3 adventure/tools/translations.py check    what CI runs; exit code 1 on a mistake
    python3 adventure/tools/translations.py status   how much of each file is translated

How texts are written and translated is in adventure/docs/translating.md.
"""
import argparse
import ast
import csv
from dataclasses import dataclass, field
from difflib import SequenceMatcher
import html
import json
from pathlib import Path
import re
import sys

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT/'server'))

from js_text import strings  # noqa: E402
from i18n import po  # noqa: E402
from i18n.catalog import FOLDER, PAGE_KINDS, SOURCE, battle_names, glossary, languages, read  # noqa: E402
from i18n.lines import BREAK, CJK, FIELD, speech  # noqa: E402

HAN = re.compile('[\u3400-\u9fff]')
WORD = re.compile('[^\\W\\d_]{2}')
# Translations are put into the pages as they are.
MARKUP = re.compile('[<>&"]')
NO_MARKUP = 'may not contain < > & or a straight ": '
# Marks a line whose Chinese is an id or never reaches a player.
SKIP = 'i18n: skip'
# Written by the catalogue itself, not found in any source file.
# Glossary entries that are everyday words as well, and lines that turn a name around.
EVERYDAY = {'伙伴', '薄荷', '面团', '屋里的人', '麦子'}
NAMELESS = {'{name}想让阿影{choice}。', '帽檐滴滴答答地漏水。它一声不吭，还在替南瓜站岗。'}  # i18n: skip
FIXED = {'、': 'between the items of a list', '，': 'between the parts of a list', '「{words}」': 'something said',
         '{speaker}：「{words}」': 'something said by someone'}
# One person under several names in Chinese.
SAME_PERSON = ({'绯', '绯姨', '绯婆婆'},)  # i18n: skip
DATA_FILES = ('data/field_skills.json', 'data/progression.json')
# Where a text may be continued with +: after a line or a sentence.
JOINT = re.compile('[\n\u3000。！？」]')
# Terminal messages, developer pages, and a frame whose title nobody sees.
NOT_TEXT = {'server/server.py', 'server/transport/lan.py', 'web/audio_demo.html',
            'web/fx_demo.html', 'web/arena-seat.html'}


@dataclass
class Text:
    text: str
    context: str = ''
    places: set = field(default_factory=set)
    hints: list = field(default_factory=list)

    @property
    def key(self):
        return po.key(self.text, self.context)


class Sources:
    """Every text of the game, and mistakes in how it is written."""

    def __init__(self, root=ROOT):
        self.root = root
        self.texts = {}
        self.errors = []
        self.names = {name for names in battle_names('zh_CN').values() for name in names}
        self.page_names = {name for kind in PAGE_KINDS for name in battle_names('zh_CN')[kind]}
        for text, hint in FIXED.items():
            self.texts[text] = Text(text, places={'server/i18n/catalog.py'}, hints=[hint])

    def scan(self):
        for path in sorted((self.root/'server').rglob('*.py')):
            if 'i18n' not in path.relative_to(self.root).parts:
                self.python(path)
        for path in sorted((self.root/'web').rglob('*')):
            if path.suffix == '.js':
                self.script(path)
            elif path.suffix == '.html':
                self.page(path)
        for name in DATA_FILES:
            self.data(name, json.loads((self.root/name).read_text(encoding='utf-8')))
        return self

    def add(self, text, place, context='', hint='', spoken='', any_language=False):
        """Split a text the way the catalogue does and note each piece."""
        for at, piece in enumerate(BREAK.split(text)):
            if at % 2:
                continue
            said = speech(piece)
            if said:
                speaker, piece = said
                spoken = speaker or spoken
                if speaker:
                    self.add(speaker, place)
            words = FIELD.sub('', piece)
            if not CJK.search(words) and not (any_language and WORD.search(words)):
                continue
            if piece in self.names and not context:
                continue  # the battle tables translate it
            entry = self.texts.setdefault(po.key(piece, context), Text(piece, context))
            entry.places.add(place)
            for note in (hint, 'said by '+spoken if spoken and said is None else ''
                         ) if not said else ('said by '+spoken if spoken else '',):
                if note and note not in entry.hints:
                    entry.hints.append(note)

    def error(self, path, line, message):
        self.errors.append(f'{path.relative_to(self.root.parent)}:{line}: {message}')

    # ---- Python ----

    def python(self, path):
        place = path.relative_to(self.root).as_posix()
        if place in NOT_TEXT:
            return
        source = path.read_text(encoding='utf-8')
        rows = source.splitlines()
        Python(self, path, place, rows).visit(ast.parse(source))

    # ---- JavaScript and HTML ----

    def script(self, path):
        place = path.relative_to(self.root).as_posix()
        source = path.read_text(encoding='utf-8')
        rows = source.splitlines()
        for found in strings(source):
            if found.use == 'text':
                self.add(found.text, place, found.context)
                if found.text in self.names-self.page_names and not found.context:
                    self.error(path, found.line, 'the page does not know this name of the battles: '
                               + found.text)
            elif (found.use == 'other' and HAN.search(found.text)
                  and SKIP not in rows[found.line-1]):
                self.error(path, found.line, f'put this text into tr(...): {found.text[:40]!r}')

    def page(self, path):
        place = path.relative_to(self.root).as_posix()
        if place in NOT_TEXT:
            return
        source = re.sub(r'<!--.*?-->|<script.*?</script>|<style.*?</style>', lambda m: re.sub(
            '[^\n]', ' ', m[0]), path.read_text(encoding='utf-8'), flags=re.S)

        def found(match):
            self.add(html.unescape(match[1].strip()), place)
            return ' '*len(match[0])
        rest = re.sub(r'<[^>]*\bdata-t\b(?!-)[^>]*>([^<]*)', lambda m: m[0][:-len(m[1])]+found(m)
                      if m[1] else m[0], source)
        for tag in re.findall(r'<[^>]*\bdata-t-label\b[^>]*>', rest):
            label = re.search(r'aria-label="([^"]*)"', tag)
            self.add(html.unescape(label[1]), place)
            rest = rest.replace(tag, ' ')
        for line, row in enumerate(rest.split('\n'), 1):
            if HAN.search(row):
                self.error(path, line, 'mark this text with data-t or data-t-label')

    def data(self, place, value):
        if isinstance(value, dict):
            for k, x in value.items():
                if not k.startswith('_'):
                    self.data(place, x)
        elif isinstance(value, list):
            for x in value:
                self.data(place, x)
        elif isinstance(value, str):
            self.add(value, place)


class Python(ast.NodeVisitor):
    """Texts of one module: every Chinese string, and any string given to say(). Comparisons, keys
    and arguments of string methods are ids.
    """

    def __init__(self, sources, path, place, rows):
        self.sources, self.path, self.place, self.rows = sources, path, place, rows

    def skipped(self, node):
        return any(SKIP in self.rows[n-1] for n in range(node.lineno, node.end_lineno+1))

    def error(self, node, message):
        if not self.skipped(node):
            self.sources.error(self.path, node.lineno, message)

    def visit_Expr(self, node):
        if not isinstance(node.value, ast.Constant):  # documentation is no text
            self.generic_visit(node)

    def visit_Compare(self, node):
        pass

    def visit_Subscript(self, node):
        self.visit(node.value)
        if not isinstance(node.slice, ast.Constant):
            self.visit(node.slice)

    def visit_Dict(self, node):
        for value in node.values:
            self.visit(value)

    def visit_Tuple(self, node):
        # ('乔叔', '早啊！') in the lines of a dialogue: tell translators who speaks.
        values = [x.value if isinstance(x, ast.Constant) and isinstance(x.value, str) else None
                  for x in node.elts]
        if len(values) == 2 and all(values) and len(values[0]) <= 7 and not self.skipped(node):
            speaker, text = values
            if HAN.search(speaker):
                self.sources.add(speaker, self.place)
            if HAN.search(text):
                self.sources.add(text, self.place, spoken=speaker if speaker in 'AB'
                                 or HAN.search(speaker) else '')
            return
        self.generic_visit(node)

    visit_List = visit_Tuple

    def visit_Constant(self, node):
        if isinstance(node.value, str) and HAN.search(node.value) and not self.skipped(node):
            self.sources.add(node.value, self.place)

    def visit_JoinedStr(self, node):
        if any(isinstance(x, ast.Constant) and HAN.search(str(x.value)) for x in node.values):
            self.error(node, "write say('…{name}…', name=…) instead of an f-string")
        for x in node.values:
            if isinstance(x, ast.FormattedValue):
                self.visit(x)

    def visit_BinOp(self, node):
        if isinstance(node.op, ast.Mod) and chinese(node.left):
            self.error(node, "write say('…{name}…', name=…) instead of %")
        if isinstance(node.op, ast.Add):
            # A text may end where another begins, but a sentence must not be made of pieces.
            for text, edge in ((node.left, -1), (node.right, 0)):
                if (chinese(text) and not JOINT.fullmatch(text.value[edge])
                        and (text.value[-3:] if edge else text.value[:3]) != ' · '):
                    other = node.right if edge else node.left
                    if not (isinstance(other, ast.Constant) and isinstance(other.value, str)
                            and BREAK.match(other.value[0 if edge else -1])):
                        self.error(node, "write say('…{name}…', name=…) instead of +")
                        break
        self.generic_visit(node)

    def visit_Call(self, node):
        name = node.func.id if isinstance(node.func, ast.Name) else ''
        if name == 'say' and node.args:
            context = node.args[1].value if len(node.args) > 1 else ''
            for text in constants(node.args[0]):
                if FIELD.findall(text) and {n for n, _ in FIELD.findall(text)} - {
                        k.arg for k in node.keywords} and all(k.arg for k in node.keywords):
                    self.error(node, 'a placeholder has no value')
                self.sources.add(text, self.place, context, any_language=True)
            for value in node.keywords:
                self.visit(value.value)
            return
        method = node.func.attr if isinstance(node.func, ast.Attribute) else ''
        if method in ('join', 'format', 'replace') and (
                chinese(node.func.value) or any(map(chinese, node.args))):
            self.error(node, 'use listing(…) or say(…): '+method+' loses the translation')
        if method in ('startswith', 'endswith', 'removeprefix', 'removesuffix', 'partition',
                      'split', 'strip', 'index', 'find', 'count'):
            self.visit(node.func)
            return
        self.generic_visit(node)


def chinese(node):
    return isinstance(node, ast.Constant) and isinstance(node.value, str) and bool(
        HAN.search(node.value))


def constants(node):
    if isinstance(node, ast.IfExp):
        return constants(node.body)+constants(node.orelse)
    return [node.value] if isinstance(node, ast.Constant) and isinstance(node.value, str) else []


# ---- Which file a text belongs to ----


def story(stem, stories):
    """bay_data, bay_talks and bay belong to one story."""
    first = stem.split('_')[0]
    return first if first in stories else stem


def area(place, stories):
    folder, _, rest = place.partition('/')
    stem = Path(rest).stem
    if '/maps/' in place and stem not in ('__init__', 'common', 'index'):
        return 'map_'+stem
    if folder == 'web':
        name = story(stem, stories)
        return 'story_'+name if '/' not in rest and name in stories else 'interface'
    if rest.startswith('stories/'):
        return 'story_'+story(stem, stories)
    if rest.startswith('activities/'):
        return 'activity_'+stem
    return 'world' if rest.startswith('world/') else 'field'


def files_for(texts, root=ROOT):
    """{file name: [Text]}. A text used in several areas goes into common.po."""
    stories = {p.stem for p in (root/'server/stories').glob('*.py')}
    out = {}
    for text in texts:
        areas = {area(p, stories) for p in text.places}
        name = areas.pop() if len(areas) == 1 else 'common'
        out.setdefault(name+'.po', []).append(text)
    return out


# ---- Commands ----


def wanted(texts, language):
    """The texts a language needs: Chinese ones for all others, and English ones for all but
    English.
    """
    for text in texts.values():
        written = SOURCE if CJK.search(FIELD.sub('', text.text)) else 'en'
        if written != language:
            yield text


def merge(texts, old):
    """Entries for the texts, with the translations of the old entries. A new text that resembles
    one that disappeared inherits its translation, marked fuzzy: shown to translators, not to
    players.
    """
    have = {e.key: e for e in old}
    keys = {t.key for t in texts}
    lost = [e for e in old if e.key not in keys and e.translation]
    out = {}
    for text in texts:
        entry = have.get(text.key)
        if not entry:
            entry = po.Entry(text.text, context=text.context)
            near = max(lost, key=lambda e: alike(e.text, text.text), default=None)
            if near and alike(near.text, text.text) >= .6:
                entry.translation, entry.previous, entry.fuzzy = near.translation, near.text, True
                entry.notes = near.notes
        entry.places, entry.hints = sorted(text.places), text.hints
        out[text.key] = entry
    return out


def alike(a, b):
    return SequenceMatcher(None, a, b, autojunk=False).ratio()


def expected(sources, language):
    """{file name: contents} as sync would write them, and the entries."""
    texts = list(wanted(sources.texts, language))
    old = [e for rows in read(language).values() for e in rows]
    merged = merge(texts, old)
    files = {name: [merged[t.key] for t in rows]
             for name, rows in sorted(files_for(texts, sources.root).items())}
    return {name: po.write(rows, language) for name, rows in files.items()}, files


def sync(sources):
    for language in languages():
        contents, files = expected(sources, language)
        folder = FOLDER/language
        for path in folder.glob('*.po'):
            if path.name not in contents:
                path.unlink()
        for name, text in contents.items():
            (folder/name).write_text(text, encoding='utf-8')
    status()


def fields(text):
    return {name for name, _ in FIELD.findall(text)}


def check(sources):
    """Mistakes that would reach a player or lose work. Untranslated texts are none: they are shown
    as they were written.
    """
    errors = list(sources.errors)
    for language in languages():
        contents, files = expected(sources, language)
        folder = FOLDER/language
        on_disk = {p.name: p.read_text(encoding='utf-8') for p in folder.glob('*.po')}
        if on_disk != contents:
            before = {e.key for rows in read(language).values() for e in rows}
            after = {e.key for rows in files.values() for e in rows}
            errors.append(f'i18n/{language}: {len(after-before)} missing and {len(before-after)} '
                          'unused texts, or files not written by the tool. '
                          'Run: python3 adventure/tools/translations.py sync')
            errors += [f'  missing: {k[:60]!r}' for k in sorted(after-before)[:10]]
            errors += [f'  unused: {k[:60]!r}' for k in sorted(before-after)[:10]]
        for name, rows in files.items():
            for e in rows:
                errors += [f'i18n/{language}/{name}: {e.text[:40]!r} {m}' for m in mistakes(e)]
                if e.fuzzy:
                    # Players would read the source text until somebody has looked at it.
                    errors.append(f'i18n/{language}/{name}: {e.previous[:40]!r} is now '
                                  f'{e.text[:40]!r}: correct the translation and delete the line with fuzzy')
        errors += glossary_mistakes(language, files)
        errors += name_mistakes(language, files)
        errors += name_twins(language, files)
    return errors


def mistakes(entry):
    if not entry.translation or entry.fuzzy:
        return
    if fields(entry.translation) != fields(entry.text):
        yield (f'has the placeholders {sorted(fields(entry.text))}, its translation '
               f'{sorted(fields(entry.translation))}')
    if '{' in FIELD.sub('', entry.translation) or '}' in FIELD.sub('', entry.translation):
        yield 'has a placeholder that cannot be read: '+entry.translation
    if MARKUP.search(entry.translation):
        yield NO_MARKUP+entry.translation
    if re.search('[\n\u3000]', entry.translation):
        yield 'must be translated as one line'


def glossary_mistakes(language, files):
    """The entry of a name must be what the glossary says."""
    names = {row['source']: row['translation'] for row in glossary(language)}
    for source, name in names.items():
        if MARKUP.search(name or ''):
            yield f'i18n/{language}/glossary.csv: {source!r} {NO_MARKUP}{name}'
    for name, rows in files.items():
        for e in rows:
            if (e.translation and not e.context and e.text in names
                    and names[e.text] != e.translation):
                yield (f'i18n/{language}/{name}: {e.text!r} is {e.translation!r}, the glossary says '
                       f'{names[e.text]!r}')


def name_mistakes(language, files):
    """People have one name in a language: a line about somebody has to use it."""
    people = [(row['source'], row['translation']) for row in glossary(language)
              if row['note'] and row['translation'][:1].isupper() and len(row['source']) > 1
              and row['source'] not in EVERYDAY]
    for name, rows in files.items():
        for e in rows:
            for source, wanted in people:
                if (source in e.text and e.translation and e.text not in NAMELESS
                        and wanted.split()[-1].lower() not in e.translation.lower()):
                    yield (f'i18n/{language}/{name}: {source!r} is called {wanted!r}, which is missing in '
                           f'{e.translation!r}')


def name_twins(language, files, people=None):
    """No two people share a name, and nobody has one of the names a trainer may get at the start."""
    if people is None:
        people = [(row['source'], row['translation']) for row in glossary(language)
                  if row['note'] and row['translation'][:1].isupper()]
    from creatures.roster import TRAINER_NAMES
    texts = {e.text: e.translation for rows in files.values() for e in rows if not e.context}
    owners = {}
    for source, name in [*people, *((hero, texts.get(hero)) for pool in TRAINER_NAMES for hero in pool)]:
        if name:  # Uncle Joe and Old Joe would be twins too
            owners.setdefault(name.split()[-1].lower(), {})[source] = name
    for twins in owners.values():
        if len(twins) > 1 and not any(set(twins) <= same for same in SAME_PERSON):
            yield f'i18n/{language}: one name for several people: '+', '.join(
                f'{source} {name}' for source, name in twins.items())


def status():
    for language in languages():
        rows = read(language)
        if not rows:
            continue
        print(f'{language}  {"file":28}{"texts":>7}{"open":>7}{"changed":>9}{"characters open":>17}')
        total = [0, 0, 0, 0]
        for name, entries in rows.items():
            still = [e for e in entries if not e.translation or e.fuzzy]
            line = [len(entries), len(still), sum(e.fuzzy for e in entries),
                    sum(len(e.text) for e in still)]
            total = [a+b for a, b in zip(total, line)]
            print(f'    {name:28}{line[0]:7}{line[1]:7}{line[2]:9}{line[3]:17}')
        print(f'    {"total":28}{total[0]:7}{total[1]:7}{total[2]:9}{total[3]:17}')


def main():
    parser = argparse.ArgumentParser(description=__doc__,
                                     formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('command', choices=('sync', 'check', 'status'))
    command = parser.parse_args().command
    if command == 'status':
        return status()
    sources = Sources().scan()
    if command == 'sync':
        print('\n'.join(sources.errors))
        return sync(sources)
    errors = check(sources)
    print('\n'.join(errors) or 'The catalogues are complete and consistent.')
    sys.exit(bool(errors))


if __name__ == '__main__':
    main()
