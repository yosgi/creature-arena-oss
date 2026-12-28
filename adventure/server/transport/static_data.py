"""Facts the browser loads once, in every language: the world, the maps and the texts of the page.

server.py answers with them and package_web.py writes them as files, under the same names. Chinese
keeps the plain name; other languages add theirs: info.json and info.en.json.
"""
from battle.sizes import SIZES
from creatures.field_data import FORMS
from creatures.roster import PARTNERS
from field.wild import WORLD
from i18n.catalog import PAGE_KINDS, SOURCE, battle_names, languages, read, translate
from transport.resources import sprites
from world.regions import MAPS


def localized(name, language):
    return name if language == SOURCE else name.replace('.json', '.'+language+'.json')


def page_texts(language):
    """Settings of a language and the texts that files in web/ use."""
    settings = languages()[language]
    names = battle_names(settings['battle']) if language != SOURCE else {}
    texts = {text: name for kind in PAGE_KINDS for text, name in names.get(kind, {}).items()}
    texts.update({e.key: e.translation for rows in read(language).values() for e in rows
             if e.translation and not e.fuzzy and any(p.startswith('web/') for p in e.places)})
    return dict(html=settings['html'], battle=settings['battle'], plural=settings['plural'],
                texts=texts)


def info(language):
    facts = dict(field=WORLD, sprites=sprites, partners=PARTNERS, battleSizes=SIZES)
    if language == SOURCE:
        return facts
    shown = translate(facts, language)
    # Speakers are found by their name in the source language, creatures too.
    shown['field']['formNames'] = FORMS
    return shown


# The browser asks for info.json with the build id and the address of the server added.
INFO = {localized('info.json', lang): info(lang) for lang in languages()}
DATA = {'i18n/languages.json': {lang: row['name'] for lang, row in languages().items()}}
for lang in languages():
    DATA['i18n/'+lang+'.json'] = page_texts(lang)
    DATA.update({localized('region-%d.json' % i, lang): translate(region, lang)
                 for i, region in enumerate(MAPS)})
