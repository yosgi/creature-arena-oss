"""Translation: the catalogue files, what a seat receives in its language, and old saves."""
import ast
import copy
import gzip
import json
import shutil
import subprocess
import sys
import tempfile
import time
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

import translations
from creatures.roster import TRAINER_NAMES
from i18n import po
from i18n.catalog import (CJK, LONGEST, SOURCE, Catalog, battle_names, languages, pick, read, recall,
                          translate)
from i18n.lines import PLURALS, Name, fill, listing, say, segments
from pages import broadcast
from rooms import saves
from rooms.room import REFUSALS, Room, refuse
from stories.meadow_data import STEPS
from transport import resources, static_data
from world.regions import TOWN

WEB = Path(__file__).resolve().parents[1]/'web'
ROOT = Path(__file__).resolve().parents[2]


def catalogue(language='en', **texts):
    return Catalog(language, [po.Entry(k, v) for k, v in texts.items()], plural='one')


class Socket:
    """Stands in for the connection of one seat and keeps what it was sent."""
    closed = False

    def __init__(self, language=SOURCE):
        self.language, self.sent = language, []

    async def send_json(self, value):
        self.sent.append(json.loads(json.dumps(value)))

    async def close(self, **_):
        self.closed = True


def room(languages=(SOURCE, SOURCE), names=('小岚', '海音')):
    r = Room()
    r.tokens = ['Alice', 'Bob']
    r.clients = [Socket(language) for language in languages]
    g = r.game
    for i in (0, 1):
        g.act(i, dict(rev=g.revision, action='ok', value=dict(name=names[i], look=i)))
    for i in (0, 1):
        g.choose(i, [i])
    return r


def chinese(value, ids=('who', 'sky')):
    """The Chinese texts of a message, without the original names that go with translated ones."""
    if isinstance(value, dict):
        for k, x in value.items():
            if k not in ids:
                yield from chinese(x)
    elif isinstance(value, list):
        # The extra last item of a row repeats its name in Chinese.
        rows = [x[:-1] if isinstance(x, list) and len(x) in (6, 9) else x for x in value]
        for x in rows:
            yield from chinese(x)
    elif isinstance(value, str) and CJK.search(value):
        yield value


class Files(unittest.TestCase):
    def test_catalogues_are_complete_and_consistent(self):
        self.assertEqual(translations.check(translations.Sources().scan()), [])

    def test_mistakes_are_reported(self):
        def found(text, translation):
            return list(translations.mistakes(po.Entry(text, translation)))
        self.assertTrue(found('{who}来了', 'Someone is here'))
        self.assertTrue(found('{who}来了', '{name} is here'))
        self.assertTrue(found('来了', 'one\ntwo'))
        self.assertTrue(found('{n}个', '{n} {n|ball'))
        self.assertFalse(found('{n}个', '{n} {n|ball|balls}'))
        self.assertFalse(found('{who}来了', ''))

    def test_people_keep_their_one_name(self):
        def found(text, translation):
            return list(translations.name_mistakes('en', {'x.po': [po.Entry(text, translation)]}))
        self.assertTrue(found('老汀路过，点了点头。', 'Laoting walks past and nods.'))
        self.assertTrue(found('弥生说，笑大一点。', 'Yayoi says, bigger smile.'))
        self.assertFalse(found('老汀路过，点了点头。', 'Old Barney walks past and nods.'))
        self.assertFalse(found('红的是草莓，绿的是薄荷。', 'Red is strawberry, green is mint.'))

    def test_nobody_shares_a_name_with_somebody_or_with_a_trainer(self):
        files = translations.read('en')
        self.assertEqual([], list(translations.name_twins('en', files)))
        found = list(translations.name_twins('en', files, [('禾伯', 'Grandpa Reed'), ('石伯', 'Old Joe'),
                                                          ('乔叔', 'Uncle Joe'), ('绯姨', 'Auntie Fei')]))
        self.assertEqual(2, len(found))
        self.assertIn('阿澈', found[1]+found[0])
        for pool in TRAINER_NAMES:  # each of them, for both trainers
            for hero in pool:
                name = next(e.translation for rows in files.values() for e in rows if e.text == hero)
                self.assertTrue(list(translations.name_twins('en', files, [('某人', 'Old '+name)])), hero)

    def test_a_changed_text_keeps_its_translation_for_the_translator_only(self):
        old = [po.Entry('灯塔的灯亮了。', 'The lighthouse is lit.')]
        entry = translations.merge([translations.Text('灯塔的灯又亮了。')], old)['灯塔的灯又亮了。']
        self.assertTrue(entry.fuzzy)
        self.assertEqual(entry.previous, '灯塔的灯亮了。')
        again = po.parse(po.write([entry], 'en'))[0]
        self.assertEqual((again.fuzzy, again.translation), (True, 'The lighthouse is lit.'))
        self.assertEqual(Catalog('en', [again]).render('灯塔的灯又亮了。'), '灯塔的灯又亮了。')

    def test_a_translation_nobody_has_looked_at_again_fails_the_check(self):
        with tempfile.TemporaryDirectory() as folder:
            folder = Path(folder)/'i18n'
            shutil.copytree(translations.FOLDER, folder)
            file = folder/'en/story_ranch.po'
            text = file.read_text(encoding='utf-8')
            entry = 'msgid "捡到一团羊毛。"'
            self.assertIn(entry, text)
            file.write_text(text.replace(entry, '#, fuzzy\n#| msgid "捡到羊毛。"\n'+entry), encoding='utf-8')
            with mock.patch.object(translations, 'FOLDER', folder), mock.patch('i18n.catalog.FOLDER', folder):
                errors = translations.check(translations.Sources().scan())
        self.assertEqual(1, len(errors), errors)
        self.assertIn('fuzzy', errors[0])

    def test_what_to_do_next_ends_like_a_sentence(self):
        """The journal puts the way there right behind it: "0 / 3" ran into "Go through…"."""
        english = {e.text: e.translation for path in (ROOT/'adventure/i18n/en').glob('*.po')
                   for e in po.parse(path.read_text(encoding='utf-8'))}
        steps = set(STEPS.values())
        for path in (ROOT/'adventure/server/stories').glob('*.py'):
            for node in ast.walk(ast.parse(path.read_text(encoding='utf-8'))):
                if isinstance(node, ast.keyword) and node.arg == 'next':
                    steps.update(n.value for n in ast.walk(node.value) if isinstance(n, ast.Constant)
                                 and isinstance(n.value, str) and CJK.search(n.value))
        self.assertTrue([text for text in steps if '{n} / 3' in text])
        for text in steps:
            with self.subTest(text):
                self.assertRegex(text, '[。！？…]$')
                self.assertRegex(english[text], '[.!?…]$')

    def test_a_text_outside_the_catalogue_is_reported(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder).resolve()/'adventure'
            (root/'server').mkdir(parents=True)
            (root/'web').mkdir()
            shutil.copytree(translations.ROOT/'data', root/'data')
            (root/'server/a.py').write_text(
                "LINE = '新的一句'\nNOTE = f'{LINE}好'\nHELLO = say('Hello there!')\n")
            (root/'web/a.js').write_text("a = '没有翻译'\nb = tr('有翻译')\n")
            (root/'web/a.html').write_text('<p>没有</p><p data-t>有</p>')
            sources = translations.Sources(root).scan()
        self.assertIn('新的一句', sources.texts)
        self.assertEqual([t.text for t in translations.wanted(sources.texts, SOURCE)],
                         ['Hello there!'])
        self.assertIn('有翻译', sources.texts)
        self.assertEqual(sorted(e.split(':')[0] for e in sources.errors),
                         ['adventure/server/a.py', 'adventure/web/a.html', 'adventure/web/a.js'])

    def test_every_language_has_its_static_files(self):
        self.assertEqual({'zh': '中文', 'en': 'English'}.items()
                         - static_data.DATA['i18n/languages.json'].items(), set())
        self.assertEqual(static_data.DATA['i18n/en.json']['texts']['火'], 'Fire')
        for language in languages():
            self.assertIn(static_data.localized('info.json', language), static_data.INFO)
            self.assertIn(static_data.localized('region-0.json', language), static_data.DATA)


class Lines(unittest.TestCase):
    def test_a_line_is_the_finished_source_text(self):
        line = '夜里，'+say('{name}有{n}个球。', name='小岚', n=2)
        self.assertEqual(line, '夜里，小岚有2个球。')
        self.assertEqual(json.dumps([line]), json.dumps(['夜里，小岚有2个球。']))
        self.assertEqual(copy.deepcopy(line).parts, line.parts)

    def test_word_order_numbers_and_lists(self):
        c = catalogue(**{'{who}给了{whom}{n}个球': '{whom} got {n} {n|ball|balls} from {who}',
                         '、': ', ', '海': 'sea', '山': 'hill'})
        gift = '{who}给了{whom}{n}个球'
        self.assertEqual(c.render(say(gift, who='A', whom='B', n=1)), 'B got 1 ball from A')
        self.assertEqual(c.render(say(gift, who='A', whom='B', n=2)), 'B got 2 balls from A')
        self.assertEqual(c.render(listing(['海', '山'])), 'sea, hill')
        self.assertEqual(listing(['海', '山']), '海、山')

    def test_names_of_players_are_never_translated(self):
        c = catalogue(**{'{who}来了': '{who} is here', '海音': 'Marina'})
        self.assertEqual(c.render(say('{who}来了', who='海音')), 'Marina is here')
        self.assertEqual(c.render(say('{who}来了', who=Name('海音'))), '海音 is here')
        self.assertEqual(c.render({'name': Name('海音')}), {'name': '海音'})

    def test_missing_translations_show_the_source(self):
        c = catalogue(**{'早。': 'Morning.'})
        self.assertEqual(c.render('早。\n晚安。'), 'Morning.\n晚安。')
        self.assertEqual(c.render(say('{n}只', n=3)), '3只')
        self.assertEqual(c.render(say('{lost}只')), '{lost}只')

    def test_a_packaged_server_can_translate(self):
        # The macOS app holds copies of server_files() and of data/, nothing else of the languages.
        with tempfile.TemporaryDirectory() as folder:
            game = Path(folder)
            for path in resources.server_files():
                target = game/path.relative_to(ROOT)
                target.parent.mkdir(parents=True, exist_ok=True)
                shutil.copy2(path, target)
            shutil.copytree(ROOT/'data/i18n', game/'data/i18n')
            code = ("from i18n.catalog import languages, translate;"
                    "print(*languages(), translate('乔叔', 'zh'), translate('乔叔', 'en'), translate('苔衣', 'en'))")
            done = subprocess.run([sys.executable, '-c', code], cwd=game/'adventure/server',
                                  capture_output=True, text=True, check=True)
        self.assertEqual(done.stdout.split(), 'zh en 乔叔 Uncle Joe Mossie'.split())

    def test_an_endless_text_in_a_save_costs_no_time(self):
        started = time.perf_counter()
        recall('花'*20+' ×'*400+'，1 金币')
        self.assertLess(time.perf_counter()-started, 1)
        longest = max(len(e.text) for rows in read('en').values() for e in rows)
        self.assertLess(longest, LONGEST)

    def test_a_name_of_the_story_wins_over_a_battle_name(self):
        c = Catalog('en', [], {'glossary': {'苔衣': 'Mossie'}, 'move': {'苔衣': 'Moss Mantle'}}, 'one')
        self.assertEqual(c.render('苔衣'), 'Mossie')

    def test_a_quotation_followed_by_another_sentence(self):
        c = catalogue(**{'信上写着': 'It says', '早。': 'Morning.', '原件不在。': 'The original is gone.',
                         '{speaker}：「{words}」': '{speaker}: “{words}”'})
        self.assertEqual(c.render('信上写着：「早。」原件不在。'), 'It says: “Morning.” The original is gone.')

    def test_dialogue_and_joined_texts(self):
        c = catalogue(**{'{speaker}：「{words}」': '{speaker}: “{words}”', '「{words}」': '“{words}”',
                         '海音': 'Marina', '早。': 'Morning.', '来。': 'Come.'})
        self.assertEqual(c.render('海音：「早。」'), 'Marina: “Morning.”')
        self.assertEqual(c.render('「早。」'), '“Morning.”')
        self.assertEqual(c.render('早。来。'), 'Morning. Come.')
        self.assertEqual(c.render('早。\u3000来。'), 'Morning.\u3000Come.')
        self.assertEqual([c.render(row) for row in segments('早。\n'+say('来。'))],
                         ['Morning.', 'Come.'])

    def test_people_stay_recognisable(self):
        c = catalogue(海音='Marina')
        self.assertEqual(c.render({'speaker': '海音'}), {'speaker': 'Marina', 'who': '海音'})

    def test_names_of_the_battles_are_shared(self):
        names = battle_names('en')
        self.assertEqual(names['pokemon']['皮卡丘'], 'Pikachu')
        self.assertEqual(translate('怪力', 'en'), 'Machamp')
        self.assertEqual(translate(say('怪力', 'move'), 'en'), 'Strength')
        ours = {e.text for rows in read('en').values() for e in rows if not e.context}
        self.assertFalse(ours & set(names['pokemon']))

    def test_an_english_story_reads_in_both_languages(self):
        line = say('{name} waves at you.', name='电龙')
        self.assertEqual(translate(line, 'en'), 'Ampharos waves at you.')
        self.assertEqual(translate(line, SOURCE), '电龙 waves at you.')
        written = Catalog(SOURCE, [po.Entry('{name} waves at you.', '{name}向你挥手。')])
        self.assertEqual(written.render(line), '电龙向你挥手。')
        # A finished sentence, as a save holds it.
        plain = Catalog(SOURCE, [po.Entry('Look at the sea.', '看海。')])
        self.assertEqual(plain.render({'id': 'sea', 'text': 'Look at the sea.'}),
                         {'id': 'sea', 'text': '看海。'})

    @unittest.skipUnless(shutil.which('node'), 'needs node')
    def test_the_browser_has_the_same_rules(self):
        template = '{n} {n|a|b|c}, {name} {gone}'
        script = (f'import * as i from {json.dumps((WEB/"i18n.js").as_uri())}\n'
                  f'const out = {{}}\nfor (const rule of {json.dumps(list(PLURALS))}) '
                  f'out[rule] = [0,1,2,5,11,12,21,22,25,111].map(n => '
                  f'i.fill({json.dumps(template)}, {{ n, name: "x" }}, rule))\n'
                  'out.pick = [["en", ["zh-CN"]], ["", ["zh-TW", "en"]], ["", ["fr-FR"]], '
                  '["gone", ["en-GB"]]].map(([a, b]) => i.pickLanguage(a, b, ["zh", "en"]))\n'
                  'console.log(JSON.stringify(out))')
        got = json.loads(subprocess.run(['node', '--input-type=module', '-e', script],
                                        capture_output=True, text=True, check=True).stdout)
        self.assertEqual(got.pop('pick'), ['en', 'zh', 'en', 'en'])
        for rule, rows in got.items():
            want = [fill(template, dict(n=n, name='x'), PLURALS[rule])
                    for n in (0, 1, 2, 5, 11, 12, 21, 22, 25, 111)]
            self.assertEqual(rows, want, rule)


class Seats(unittest.IsolatedAsyncioTestCase):
    async def test_two_seats_read_their_own_language(self):
        r = room((SOURCE, 'en'))
        await broadcast(r)
        chinese, english = (c.sent[-1] for c in r.clients)
        self.assertEqual(chinese['scene']['trip']['point']['title'], '出发的早晨')
        self.assertEqual(english['scene']['trip']['point']['title'], 'The morning we set off')
        # 海音 is also a person of the story, but here it is what a player calls himself.
        for packet in (chinese, english):
            self.assertEqual([p['name'] for p in packet['players']], ['小岚', '海音'])

    async def test_a_chinese_seat_gets_the_message_untouched(self):
        r = room()
        view = r.game.view(0)
        self.assertIs(translate(view, SOURCE), view)

    async def test_both_seats_read_one_notice(self):
        r = room((SOURCE, 'en'))
        f = r.game.field
        line = say('{mon}听到了动静！', mon='电龙')
        for i in (0, 1):
            f.notice(i, line)
        await broadcast(r)
        shown = [json.dumps(c.sent[-1], ensure_ascii=False) for c in r.clients]
        self.assertIn('电龙听到了动静！', shown[0])
        self.assertIn('Ampharos heard something!', shown[1])

    async def test_errors_have_a_code_in_every_language(self):
        for reason in REFUSALS:
            chinese, english = Socket(), Socket()
            await refuse(chinese, reason)
            await refuse(english, reason, 'en')
            self.assertEqual(chinese.sent[0], dict(error=REFUSALS[reason], reason=reason))
            self.assertEqual(english.sent[0]['reason'], reason)
            self.assertFalse(CJK.search(english.sent[0]['error']), reason)

    async def test_an_unknown_language_reads_the_source(self):
        for wanted in ('xx', None, 5, ['en'], '../en'):
            self.assertEqual(pick(wanted), SOURCE)

    async def test_the_battle_gets_the_language_of_each_seat(self):
        r = room((SOURCE, 'en'))
        game = SimpleNamespace(locales=['zh_CN', 'zh_CN'])
        fight = SimpleNamespace(seats=[1, 0], game=game)
        r.game.field.fights = [fight, fight]
        for i in (0, 1):
            r.match(i)
        self.assertEqual(game.locales, ['en', 'zh_CN'])


class Saves(unittest.IsolatedAsyncioTestCase):
    def save(self, folder, r):
        r.path = Path(folder)/'ABCDEFGH.gz'
        value = json.loads(json.dumps(saves.snapshot(r)))
        r.path.write_bytes(gzip.compress(json.dumps(value, ensure_ascii=False).encode()))
        back = Room()
        back.path = r.path
        self.assertTrue(saves.restore(back, 'Alice'))
        return value, back

    async def test_finished_sentences_are_plain_text_on_disk_and_readable_in_english(self):
        r = room()
        f = r.game.field
        f.record(0, say('在潮汐镇领到了{mon}。', mon='电龙'))
        f.record(0, '一句谁也不认识的老话。')
        with tempfile.TemporaryDirectory() as folder:
            value, back = self.save(folder, r)
        self.assertIn('在潮汐镇领到了电龙。', json.dumps(value, ensure_ascii=False))
        log = json.dumps(translate(back.game.field.log, 'en'), ensure_ascii=False)
        self.assertIn('Received Ampharos in Tide Town.', log)
        self.assertIn('一句谁也不认识的老话。', log)

    async def test_loading_and_saving_changes_no_text(self):
        r = room()
        with tempfile.TemporaryDirectory() as folder:
            first, back = self.save(folder, r)
            second = json.loads(json.dumps(saves.snapshot(back)))
        self.assertEqual(first['data'], second['data'])
        self.assertEqual([p['name'] for p in second['players']], ['小岚', '海音'])

    async def test_names_in_old_sentences_stay_names(self):
        line = recall('海音 获得了 3 点经验', names=['海音'])
        self.assertEqual(line, '海音 获得了 3 点经验')
        self.assertEqual(translate(line, 'en'), '海音 gained 3 EXP')

    async def test_the_language_is_not_part_of_the_save(self):
        r = room(('en', 'en'))
        await broadcast(r)
        text = json.dumps(saves.snapshot(r), ensure_ascii=False)
        self.assertNotIn('Tide Town', text)


class World(unittest.TestCase):
    def test_the_first_part_of_the_story_is_in_english(self):
        # Every text of these files is translated; the others wait for translators.
        done = {'common.po', 'field.po', 'interface.po', 'world.po', 'story_tide.po',
                'story_dragon_photo.po', 'story_lamplight.po', 'activity_life.po',
                'activity_shop.po'}
        for name, entries in read('en').items():
            if name in done:
                self.assertEqual([e.text for e in entries if not e.translation], [], name)

    def test_the_opening_shows_no_chinese(self):
        r = room(names=('Ann', 'Ben'))
        view = translate(r.game.view(0), 'en')
        region = translate(static_data.DATA[f'region-{TOWN}.json'], 'en')
        self.assertEqual(list(chinese(view['scene']['trip']['point'])), [])
        self.assertEqual(list(chinese(region)), [])
        self.assertEqual(list(chinese(view)), [])


if __name__ == '__main__':
    unittest.main()
