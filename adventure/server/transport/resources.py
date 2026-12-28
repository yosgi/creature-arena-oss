"""Files shared by the local web server and the Pages build."""
import os
from pathlib import Path
import xml.etree.ElementTree as ET

from creatures.roster import PARTNERS
from field.wild import WORLD
from stories import eggs, people, ranch_eggs
from transport import stand_ins

ROOT = Path(__file__).resolve().parents[2]
ASSETS = ROOT.parent/'assets'
# Files directly in adventure/web, served under their own name. A new one must be listed here, or
# neither the local server nor the Pages build will ship it. Scripts and style sheets in the
# subfolders of web/ are found below.
WEB_FILES = (
    'build.js', 'game.js', 'popup.js', 'art.js', 'life.js', 'school.js', 'north.js', 'valley.js',
    'places.js', 'field.js', 'world.js', 'core.js', 'signs.js', 'direct.js', 'style.css',
    'couch.html', 'arena-seat.html', 'couch.js', 'pad.js', 'shared-hand.js', 'ceremony.js',
    'emotes.js', 'audio.js', 'story_music.js', 'battle_intro.js', 'modes.js', 'talk.js',
    'roadworks.js', 'warmup.js', 'fx.js', 'lighting.js', 'wind.js', 'daylight.js', 'skills.js', 'shop.js', 'fishing.js', 'rod.js', 'swimmers.js', 'moon_rim.js',
    'fog_art.js', 'fog_dream.js', 'map_detail.js', 'map_props.js', 'actions.js', 'palette.js', 'terrain.js',
    'grain.js', 'shores.js', 'water_fx.js', 'ground.js',
    'terrain_worker.js', 'flora.js', 'dragon.js', 'dragon_head.js', 'people.js', 'titles.js', 'bay.js', 'bay_art.js',
    'ui_size.js', 'weather.js', 'town.js', 'town_art.js', 'town_rooms.js', 'town_games.js', 'gyms.js',
    'speakers.js', 'town_shared.js', 'town_pixels.js', 'town_props.js', 'town_scenes.js',
    'town_painter.js', 'speakers.css', 'mounts.js', 'gear_art.js', 'trainer_art.js', 'gestures.js', 'steeds.js',
    'face_marks.js', 'i18n.js', 'reveal.js', 'choices.js',
    'battle_rehearsal.json', 'sprite_worker.js', 'sprite_bakery.js', 'sprite_measure.js', 'lit_by.js', 'hair_art.js', 'outfit_art.js', 'gear_items.js',
    'town_houses.js', 'ranch_people.js', 'ranch_blanket.js', 'tide.js', 'tide_folk.js', 'tide_folk_looks.js', 'lake_folk_looks.js', 'maple_folk_looks.js',
)


def server_files(root=ROOT):
    """What the server reads from adventure/ besides FILES, for packages that bring their own server."""
    return sorted(path for glob in ('server/**/*.py', 'data/*.json', 'battle/referee.gd', 'i18n/*/*.po',
                                    'i18n/*/language.json', 'i18n/*/glossary.csv')
                  for path in root.glob(glob))


FILES = {'/': ROOT/'web/index.html', **{'/'+name: ROOT/'web'/name for name in WEB_FILES}}
# Modules and style sheets in the subfolders of web/ keep their path as their URL.
FILES.update({'/'+path.relative_to(ROOT/'web').as_posix(): path
              for path in sorted((ROOT/'web').glob('*/*')) if path.suffix in ('.js', '.css')})
FILES['/tiles.png'] = ASSETS/'terrain/punyworld-overworld-tileset.png'
WORLD['people'] = people.catalog()
WORLD['eggs'] = eggs.public()
for atlas in ('world-houses.png', 'world-landscape.png'):
    FILES['/'+atlas] = ROOT/'web'/atlas
for track in ['menu', 'battle', 'battle_hard']:
    FILES['/'+track+'.mp3'] = ASSETS/'audio/music'/(track+'.mp3')
BUNDLE = ROOT.parent/'build/prologue-battle'
for ext in ['html', 'js', 'wasm', 'pck', 'audio.worklet.js', 'audio.position.worklet.js']:
    FILES['/arena/index.'+ext] = BUNDLE/('index.'+ext)
# Extra animations needed by the story. Other forms only ship walking and idling, to keep the
# download small.
STORY_ANIMS = {'ninetales': ('HitGround',), 'gengar': ('Pain', 'HitGround'), 'snorlax': ('Sleep',),
               'gyarados': ('Attack', 'Hurt', 'Sleep'), 'magikarp': ('Attack', 'Hurt', 'Sleep'),
               'rapidash': ('Attack',), 'growlithe': ('Sleep',), 'arcanine': ('Sleep',)}
SLEEPERS = eggs.sleepers(eggs.TABLE.values()) | set(ranch_eggs.BIRDS)  # tired from the sea
species_by_id = {i: p['id'] for i, p in enumerate(PARTNERS)}
species_by_id.update(lamp='ampharos', marill='marill')
# The story aliases above (lamp, marill) are separate keys. The open world always asks for
# wild_<form>, so every form that is not a partner's first stage needs its own entry.
partner_ids = {p['id'] for p in PARTNERS}
for species in WORLD['forms']:
    if species not in partner_ids:
        species_by_id['wild_'+species] = species


def animations_of(ident, species):
    """What the client may ask for. Ampharos's tail swing (Shoot) and closed eyes (Sleep) are only
    for the one at the lighthouse (web/dragon.js)."""
    lighthouse = ('Shoot', 'Sleep') if ident == 'lamp' else ()
    sleep = ('Sleep',) if species in SLEEPERS else ()
    return {'Walk', 'Idle', *STORY_ANIMS.get(species, ()), *lighthouse, *sleep}


def load_sprites(folder):
    """Files by URL, [width, height, frames] by sheet, and the species shown as stand-ins."""
    files, sheets, missing = {}, {}, set()
    types = stand_ins.types()
    for ident, species in species_by_id.items():
        base, wanted = folder/species, animations_of(ident, species)
        if not (base/'AnimData.xml').is_file():
            missing.add(species)
            for name in wanted:
                files[f'/{ident}{name}.png'] = stand_ins.sheet(types.get(species))
                sheets[f'{ident}{name}'] = [stand_ins.SIZE, stand_ins.SIZE, stand_ins.FRAMES]
            continue
        files['/credits/'+species] = base/'credits.txt'
        anims = {a.findtext('Name'): a
                 for a in ET.parse(base/'AnimData.xml').findall('./Anims/Anim')}
        for name, anim in anims.items():
            source = anim.findtext('CopyOf', name)
            anim = anims[source] if source in anims else anim
            file = base/(source+'-Anim.png')
            if name not in wanted or not file.exists():
                continue
            key = f'{ident}{name}'
            files['/'+key+'.png'] = file
            sheets[key] = [int(anim.findtext(k)) for k in ('FrameWidth', 'FrameHeight')]
            sheets[key].append(len(anim.findall('./Durations/Duration')))
    return files, sheets, missing


sprite_files, sprites, missing_art = load_sprites(ASSETS/'pokemon')
FILES.update(sprite_files)


def art_notice(missing=missing_art):
    """A line for the console when sprites are missing; empty otherwise."""
    return ('Creatures shown as stand-ins, because their sprites are not installed '
            f'(tools/install_art.py): {len(missing)}' if missing else '')


def require_art(missing=missing_art, environ=os.environ):
    """Stops a release that lacks sprites, unless it is meant to have stand-ins."""
    if missing and environ.get('ALLOW_STAND_INS') != '1':
        raise SystemExit(f"{art_notice(missing)}: {', '.join(sorted(missing))}\n"
                         'Set ALLOW_STAND_INS=1 to build with stand-ins.')
