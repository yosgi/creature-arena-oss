"""Builds the whole website and checks the result. Needs Godot, like the build itself."""
from html.parser import HTMLParser
import json
from pathlib import Path
import posixpath
import re
import shutil
import subprocess
import sys
import tempfile
import unittest

SITE = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(SITE))
import build  # noqa: E402
from wiki import ROOT, updates  # noqa: E402
from wiki.pages import LANGUAGES, Options, Site, place_picture, read_settings  # noqa: E402
from wiki.texts import community_texts  # noqa: E402

CHINESE = re.compile(r'[\u4e00-\u9fff]+')
# The link to the other language, and the shape that Fire Blast draws.
INTENDED = {'中文', '大'}
PUBLISHED = {
    'url': 'https://example.com/arena', 'repository': 'https://example.com/owner/arena',
    'art': 'https://example.com/owner/art.git',
    'play': {'mac': 'https://example.com/mac', 'battle': '', 'adventure': 'https://example.com/play'},
    'comments': {'repo': 'owner/arena', 'repo_id': 'R1', 'category': 'Comments',
                 'category_id': 'C1'}}


class Page(HTMLParser):
    def __init__(self, text):
        super().__init__()
        self.links, self.ids, self.words, self.skip = [], set(), [], 0
        self.feed(text)

    def handle_starttag(self, tag, attrs):
        attrs = dict(attrs)
        self.links += [attrs[name] for name in ('href', 'src') if name in attrs]
        self.ids.add(attrs.get('id'))
        self.skip += tag in ('script', 'style')

    def handle_endtag(self, tag):
        self.skip -= tag in ('script', 'style')

    def handle_data(self, data):
        if not self.skip:
            self.words.append(data)


class BuiltSite(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        build.export_dex()
        folder = tempfile.TemporaryDirectory()
        cls.addClassCleanup(folder.cleanup)
        game = Path(folder.name)/'game'
        game.mkdir()
        (game/'index.html').write_text(
            '<head><base href="/"></head><canvas id="canvas"></canvas><script src="index.js"></script>')
        (game/'index.js').touch()
        cls.out = Path(folder.name)/'web'
        cls.site = Site(Options(cls.out, PUBLISHED, game=game))
        cls.count = cls.site.build()
        cls.pages = {path.relative_to(cls.out).as_posix(): Page(path.read_text(encoding='utf-8'))
                     for path in cls.out.rglob('*.html')}

    def test_every_page_exists_in_every_language(self):
        chinese, english = ({name.partition('/')[2] for name in self.pages
                             if name.startswith(language+'/')} for language in LANGUAGES)
        self.assertEqual(chinese, english)
        self.assertEqual(len(chinese)+len(english), self.count)
        self.assertGreater(len(chinese), len(self.site.dex.creatures)+len(self.site.dex.moves))

    def test_links_lead_to_files(self):
        files = {path.relative_to(self.out).as_posix() for path in self.out.rglob('*')
                 if path.is_file()}
        broken = set()
        for name, page in self.pages.items():
            for link in page.links:
                if re.match(r'[a-z]+:|//', link):
                    continue
                self.assertFalse(link.startswith('/'), f'{name}: {link} breaks under a base path')
                address, _, anchor = link.partition('#')
                target = name
                if address := address.partition('?')[0]:
                    target = posixpath.normpath(posixpath.join(posixpath.dirname(name), address))
                    if address.endswith(('/', '.')):
                        target = posixpath.normpath(target+'/index.html')
                if target not in files or anchor and anchor not in self.pages[target].ids:
                    broken.add((name, link))
        self.assertEqual(sorted(broken)[:10], [])

    def test_travel_skills_agree_on_all_pages(self):
        story = self.site.stories['en']
        self.assertEqual([skill.name for skill in story.skills], ['Cut', 'Rock Smash', 'Strength'])
        self.assertEqual(story.skills_of('charizard'), ['Cut', 'Strength'])
        self.assertEqual(story.skills_of('skarmory'), [])

    def test_no_paragraph_is_empty(self):
        for path in self.out.rglob('*.html'):
            self.assertNotIn('<p></p>', path.read_text(encoding='utf-8'), path)

    def test_scripts_find_what_they_import(self):
        """The people are drawn by files of the game; each file they import must be copied too."""
        checked = 0
        for path in (self.out/'static').rglob('*.js'):
            for name in re.findall(r'''^(?:import|export)\b[^'"=()]*['"](\.\.?/[^'"]+)''', path.read_text(encoding='utf-8'), re.M):
                checked += 1
                self.assertTrue((path.parent/name).is_file(), f'{path.name} imports {name}')
        self.assertGreater(checked, 4)

    @unittest.skipUnless(shutil.which('node'), 'needs Node')
    def test_portraits_load_and_keep_the_language_of_the_page(self):
        page = """const root = { lang: 'en' }
            globalThis.document = { documentElement: root, querySelectorAll: () => [] }
            await import(process.argv[1])
            console.log(root.lang)"""
        (self.out.parent/'package.json').write_text('{"type": "module"}')
        run = subprocess.run(['node', '--input-type=module', '-e', page, (self.out/'static/people.js').as_uri()],
                             capture_output=True, text=True)
        self.assertEqual(run.stdout.strip(), 'en', run.stderr)

    def test_the_game_runs_from_its_folder(self):
        page = (self.out/'play/battle/index.html').read_text()
        self.assertNotIn('<base', page)
        self.assertIn('window.soloOnly = true', page)
        self.assertIn('../../play/battle/', self.pages['en/play/index.html'].links)

    def test_english_pages_hold_no_chinese(self):
        found = {(name, words) for name, page in self.pages.items() if name.startswith('en/')
                 for words in CHINESE.findall(' '.join(page.words)) if words not in INTENDED}
        self.assertEqual(sorted(found)[:10], [])

    def test_settings_reach_the_pages(self):
        post = next(self.out.glob('en/updates/*/index.html')).read_text(encoding='utf-8')
        self.assertIn('data-comments', post)
        self.assertIn('https://example.com/play', (self.out/'en/play/index.html').read_text())
        self.assertIn('install_art.py https://example.com/owner/art.git\n',
                      (self.out/'en/play/index.html').read_text())
        self.assertIn('https://example.com/mac', (self.out/'zh/play/index.html').read_text())
        self.assertIn('https://example.com/arena/zh/dex/', (self.out/'sitemap.xml').read_text())


class Sources(unittest.TestCase):
    def test_both_languages_have_the_same_words(self):
        chinese, english = (json.loads((SITE/'text'/f'{language}.json').read_text(encoding='utf-8'))
                            for language in LANGUAGES)
        self.assertEqual(chinese.keys(), english.keys())
        for key, text in chinese.items():
            other = english[key]
            self.assertIs(type(text), type(other), key)
            if isinstance(text, list):
                self.assertEqual(len(text), len(other), key)
            else:
                self.assertEqual(*(sorted(re.findall(r'{(\w+)', words)) for words in (text, other)),
                                 key)

    def test_settings_have_the_expected_names(self):
        self.assertEqual(read_settings().keys(), PUBLISHED.keys())

    def test_a_new_place_needs_no_picture(self):
        self.assertEqual(place_picture('tide_town'), 'static/places/tide_town.webp')
        self.assertTrue((SITE/place_picture('not_drawn_yet')).is_file())

    def test_community_packs_bring_their_own_words(self):
        with tempfile.TemporaryDirectory() as folder:
            index = Path(folder)/'index.json'
            index.write_text(json.dumps({'packs': [
                'res://data/johto/0152_chikorita.json',
                'res://docs/examples/community/mossling.json']}))
            texts, = community_texts(index)
        self.assertEqual(texts['en']['pokemon.mossling.stage1'], 'Mossling')

    def test_updates_cannot_carry_scripts(self):
        text = updates.to_html('<script>x</script> **a** <img onerror=x>', ROOT)
        self.assertNotRegex(text, '<script|<img')
        self.assertIn('<strong>a</strong>', text)
        for link in ('[a](javascript:x)', '[a](JavaScript&#58;x)', '![a](data:x)'):
            with self.subTest(link), self.assertRaises(ValueError):
                updates.to_html(link, ROOT)

    def test_an_update_needs_both_languages(self):
        with tempfile.TemporaryDirectory() as folder:
            post = Path(folder)/'2026-01-02-news'
            post.mkdir()
            (post/'en.md').write_text('# News\n\nFirst *words* & 5 < 6.\n\nMore.\n')
            loaded, = updates.load('en', Path(folder))
            self.assertEqual((loaded.title, loaded.summary), ('News', 'First words & 5 < 6.'))
            with self.assertRaisesRegex(ValueError, 'zh.md is missing'):
                updates.load('zh', Path(folder))


if __name__ == '__main__':
    unittest.main()
