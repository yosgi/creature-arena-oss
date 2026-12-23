"""The update log: one folder per post in site/content/updates, named <date>-<slug>, with a Markdown
file for each language. The first line of a file is its title: `# Title`.
"""
from dataclasses import dataclass
from datetime import date
import html
import re

import markdown

from wiki import SITE

FOLDER = SITE/'content/updates'
SAFE_ADDRESS = re.compile(r'https?://|mailto:|[^:]*$')
NAME = re.compile(r'(\d{4}-\d{2}-\d{2})-([a-z0-9-]+)')


@dataclass
class Post:
    slug: str
    day: date
    title: str
    summary: str  # its first paragraph, as plain text
    html: str


def to_html(text, source):
    """Markdown without raw HTML: tags are shown as text, and links cannot run scripts."""
    converter = markdown.Markdown(extensions=['tables', 'sane_lists'])
    converter.preprocessors.deregister('html_block')
    converter.inlinePatterns.deregister('html')
    result = converter.convert(text)
    for address in re.findall(r'(?:href|src)="([^"]*)"', result):
        if not SAFE_ADDRESS.match(html.unescape(address)):
            raise ValueError(f'{source}: the link {address} is not allowed')
    return result


def load(language, folder=FOLDER):
    """Posts in this language, newest first."""
    posts = []
    for path in sorted(folder.iterdir(), reverse=True):
        if path.name.startswith('.'):
            continue
        name = NAME.fullmatch(path.name)
        if not name:
            raise ValueError(f'{path}: name the folder <year>-<month>-<day>-<short-name>')
        source = path/(language+'.md')
        if not source.is_file():
            raise ValueError(f'{path}: {language}.md is missing')
        title, _, body = source.read_text(encoding='utf-8').partition('\n')
        if not title.startswith('# '):
            raise ValueError(f'{source}: the first line must be "# Title"')
        first = to_html(body.strip().split('\n\n')[0], source)
        summary = html.unescape(re.sub(r'<[^>]+>', '', first))
        summary = summary.replace('\n', '' if language == 'zh' else ' ')
        posts.append(Post(path.name, date.fromisoformat(name[1]), title[2:].strip(), summary,
                          to_html(body, source)))
    return posts
