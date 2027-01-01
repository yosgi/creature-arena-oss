"""Puts everything together and writes the pages of all languages."""
from dataclasses import dataclass
from functools import partial
import html
import json
import posixpath
import re
import shutil

from jinja2 import Environment, FileSystemLoader, StrictUndefined

from wiki import ROOT, SITE, dex, project, sprites, story, updates
from wiki.texts import Texts

WEB = (ROOT/'adventure/web').resolve()
LANGUAGES = ('zh', 'en')
HTML_LANGUAGE = {'zh': 'zh-CN', 'en': 'en'}
# Pages of the main menu: path, key of the title.
MENU = (('updates/', 'nav.updates'), ('story/', 'nav.story'), ('people/', 'nav.people'),
        ('dex/', 'nav.dex'), ('moves/', 'nav.moves'), ('join/', 'nav.join'),
        ('code/', 'nav.code'))
# Modules of the story adventure that draw its people; the website uses them unchanged.
DRAWING = ('trainer_art.js', 'gear_art.js', 'valley.js')
IMPORT = re.compile(r"""^(?:import|export)\b[^'"=()]*['"](\.\.?/[^'"]+)""", re.M)


@dataclass
class Options:
    out: object
    settings: dict
    preview: bool = False  # shows where comments will be, before they are set up
    game: object = None  # folder with a web export of the auto-battler


class Site:
    def __init__(self, options):
        self.options = options
        self.settings = options.settings
        self.texts = {language: Texts(language) for language in LANGUAGES}
        self.dex = dex.Dex.load(list(self.texts.values()))
        self.stories = {language: story.Story(language) for language in LANGUAGES}
        self.posts = {language: updates.load(language) for language in LANGUAGES}
        self.facts = project.facts()
        self.sprites, self.artists = {}, {}
        self.paths = []
        self.env = Environment(loader=FileSystemLoader(SITE/'templates'), autoescape=True,
                               undefined=StrictUndefined, trim_blocks=True, lstrip_blocks=True)
        self.env.filters['thousands'] = lambda value: f'{value:,}'

    def build(self):
        out = self.options.out
        if out.exists():
            shutil.rmtree(out)
        shutil.copytree(SITE/'static', out/'static')
        for source in drawing_modules():
            target = out/'static'/source.relative_to(WEB)
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(source, target)
        if self.options.game:
            self._copy_game()
        for creature in self.dex.creatures:
            sprite = sprites.cut(creature.id, out/'sprites'/(creature.id+'.png'))
            if sprite:
                self.sprites[creature.id] = sprite
                self.artists[creature.id] = sprites.artists(creature.id)
        self._write_root()
        for language in LANGUAGES:
            self._write_language(language)
        (out/'.nojekyll').touch()  # GitHub Pages would leave out some files otherwise
        if self.settings['url']:
            self._write_sitemap()
        return len(self.paths)

    def _copy_game(self):
        target = self.options.out/'play/battle'
        shutil.copytree(self.options.game, target,
                        ignore=shutil.ignore_patterns('*.import', '*.log', '*.txt', '*.gz'))
        page = target/'index.html'
        text = page.read_text(encoding='utf-8')
        # The export expects to be at the root of its server, and leaves the size of its picture to
        # the page. 900x1600 is sharp on phones without using too much of their memory. soloOnly hides
        # the menu entries for the story, the move gallery and online rooms, which are not on this site.
        for old, new in (
                ('<base href="/">', ''),
                ('<canvas id="canvas">', '<canvas id="canvas" width="900" height="1600">'),
                ('</head>', '<link rel="stylesheet" href="../../static/game.css">'
                            '<script>window.soloOnly = true</script></head>')):
            if old not in text:
                raise ValueError(f'{self.options.game}/index.html: {old} not found')
            text = text.replace(old, new, 1)
        page.write_text(text, encoding='utf-8')

    def _write(self, path, text):
        target = self.options.out/path
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_text(text, encoding='utf-8')

    def _write_root(self):
        self._write('index.html', self.env.get_template('language.html').render(
            languages=LANGUAGES))

    def _write_language(self, language):
        page = partial(self._page, language)
        world, posts, book = self.stories[language], self.posts[language], self.dex
        page('', 'home.html', posts=posts[:3])
        page('play/', 'play.html')
        page('updates/', 'updates.html', posts=posts)
        for n, post in enumerate(posts):
            page(f'updates/{post.slug}/', 'post.html', post=post,
                 newer=posts[n-1] if n else None, older=posts[n+1] if n+1 < len(posts) else None)
        self._write(f'{language}/updates/feed.xml', self._feed(language, posts))
        page('story/', 'story.html')
        for episode in world.episodes:
            page(f'story/{episode.id}/', 'episode.html', episode=episode)
        page('people/', 'people.html')
        page('dex/', 'dex.html')
        for n, creature in enumerate(book.creatures):
            page(f'dex/{creature.id}/', 'creature.html', creature=creature,
                 previous=book.creatures[n-1],
                 following=book.creatures[(n+1) % len(book.creatures)])
        page('moves/', 'moves.html')
        for move in book.moves:
            page(f'moves/{move.slug}/', 'move.html', move=move)
        page('travel/', 'travel.html')
        page('join/', 'join.html')
        page('code/', 'code.html')
        page('credits/', 'credits.html')

    def _page(self, language, path, template, **values):
        texts = self.texts[language]
        here = f'{language}/{path}'
        self.paths.append(here)

        def link(target='', other=None):
            """Relative address, so that the site works under any base address."""
            return self._relative(here, f'{other or language}/{target}')

        def sprite(form, box=96, most=3):
            return self.env.get_template('sprite.html').module.sprite(
                self.dex.by_id[form], self.sprites.get(form),
                file(f'sprites/{form}.png'), box, most, self.dex.by_id[form].name(texts))

        def place(zone):
            return file(place_picture(zone))

        file = partial(self._relative, here)
        self._write(here+'index.html', self.env.get_template(template).render(
            language=language, html_language=HTML_LANGUAGE, languages=LANGUAGES, path=path,
            menu=MENU, texts=texts, all_texts=list(self.texts.values()), ui=texts.ui,
            game=texts.game, link=link, file=file, sprite=sprite, place=place,
            settings=self.settings,
            preview=self.options.preview, has_game=bool(self.options.game), dex=self.dex,
            world=self.stories[language],
            facts=self.facts, sprites=self.sprites, artists=self.artists,
            generations=dex.GENERATIONS, stats=dex.STATS, repo=self._repo, **values))

    def _repo(self, path=''):
        """Address of a page or file of the repository; empty before it is public."""
        base = self.settings['repository'].rstrip('/')
        return f'{base}/{path}' if base else ''

    @staticmethod
    def _relative(here, target):
        address = posixpath.relpath(target or '.', here or '.')
        return address+'/' if target.endswith('/') or not target else address

    def _feed(self, language, posts):
        base = f"{self.settings['url'].rstrip('/')}/{language}/updates/"
        ui, safe = self.texts[language].ui, html.escape
        entries = ''.join(
            f'<entry><title>{safe(p.title)}</title><id>{safe(base)}{p.slug}/</id>'
            f'<link href="{safe(base)}{p.slug}/"/><updated>{p.day}T00:00:00Z</updated>'
            f'<summary>{safe(p.summary)}</summary></entry>' for p in posts)
        newest = posts[0].day if posts else '1970-01-01'
        return ('<?xml version="1.0" encoding="utf-8"?>\n<feed xmlns="http://www.w3.org/2005/Atom">'
                f"<title>{safe(ui('site.name'))}</title><id>{safe(base)}</id>"
                f'<link href="{safe(base)}"/><updated>{newest}T00:00:00Z</updated>'
                f"<author><name>{safe(ui('site.name'))}</name></author>{entries}</feed>\n")

    def _write_sitemap(self):
        base = self.settings['url'].rstrip('/')
        rows = ''.join(f'<url><loc>{html.escape(base)}/{path}</loc></url>' for path in self.paths)
        self._write('sitemap.xml', '<?xml version="1.0" encoding="utf-8"?>\n<urlset xmlns='
                    f'"http://www.sitemaps.org/schemas/sitemap/0.9">{rows}</urlset>\n')


def drawing_modules():
    """The modules in DRAWING and every module they import, directly or not."""
    found, waiting = set(), [(WEB/name).resolve() for name in DRAWING]
    while waiting:
        module = waiting.pop()
        if module not in found:
            found.add(module)
            waiting += [(module.parent/name).resolve() for name in IMPORT.findall(module.read_text(encoding='utf-8'))]
    return sorted(found)


def place_picture(zone):
    """The picture of a place, or a drawn landscape until export/places.cjs has taken one."""
    picture = f'static/places/{zone}.webp'
    return picture if (SITE/picture).is_file() else 'static/place.svg'


def read_settings():
    return json.loads((SITE/'site.json').read_text(encoding='utf-8'))
