"""All words of the website in one language: its own, and those the game already has."""
from functools import lru_cache
import json

from wiki import ROOT, SITE

# Language of the site -> table of the game.
LOCALES = {'zh': 'zh_CN', 'en': 'en'}


@lru_cache(maxsize=1)
def game_tables():
    tables = {locale: {} for locale in LOCALES.values()}
    for path in sorted((ROOT/'data/i18n').glob('*.json')):
        for locale, texts in json.loads(path.read_text(encoding='utf-8')).items():
            tables[locale].update(texts)
    return tables


class Texts:
    """A missing key is an error, so that a page never shows a key or a blank."""

    def __init__(self, language):
        self.language = language
        self.table = game_tables()[LOCALES[language]]
        self.own = json.loads((SITE/'text'/(language+'.json')).read_text(encoding='utf-8'))

    def ui(self, key, **values):
        return self.own[key].format(**values) if values else self.own[key]

    def game(self, key, **values):
        return self.table[key].format(**values) if values else self.table[key]

    def has(self, key):
        return key in self.table
