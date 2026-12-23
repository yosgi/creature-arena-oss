"""Files shared by the local web server and the Pages build."""
from pathlib import Path
import xml.etree.ElementTree as ET

from creatures.roster import PARTNERS
from field.wild import WORLD
from stories import people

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
    'roadworks.js', 'warmup.js', 'fx.js', 'skills.js', 'shop.js', 'fishing.js', 'swimmers.js',
    'fog_art.js', 'map_detail.js', 'map_props.js', 'actions.js', 'palette.js', 'terrain.js',
    'terrain_worker.js', 'flora.js', 'dragon.js', 'people.js', 'titles.js', 'bay.js', 'bay_art.js',
    'tv.css', 'weather.js', 'town.js', 'town_art.js', 'town_rooms.js', 'town_games.js', 'gyms.js',
    'speakers.js', 'town_shared.js', 'town_pixels.js', 'town_props.js', 'town_scenes.js',
    'town_painter.js', 'speakers.css', 'mounts.js', 'gear_art.js', 'trainer_art.js', 'steeds.js',
    'i18n.js', 'reveal.js', 'choices.js',
    'battle_rehearsal.json', 'sprite_worker.js', 'sprite_bakery.js', 'sprite_measure.js',
    'town_houses.js',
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
for atlas in ('world-houses.png', 'world-landscape.png'):
    FILES['/'+atlas] = ROOT/'web'/atlas
for track in ['menu', 'battle', 'battle_hard']:
    FILES['/'+track+'.mp3'] = ASSETS/'audio/music'/(track+'.mp3')
if not (ASSETS/'pokemon/pikachu/AnimData.xml').is_file():
    raise RuntimeError(
        'The story adventure needs the optional art package. Run: python3 tools/install_art.py <path-or-url>')
BUNDLE = ROOT.parent/'build/prologue-battle'
for ext in ['html', 'js', 'wasm', 'pck', 'audio.worklet.js', 'audio.position.worklet.js']:
    FILES['/arena/index.'+ext] = BUNDLE/('index.'+ext)
sprites = {}
# Extra animations needed by the story. Other forms only ship walking and idling, to keep the
# download small.
STORY_ANIMS = {'ninetales': ('HitGround',), 'gengar': ('Pain', 'HitGround'), 'snorlax': ('Sleep',),
               'gyarados': ('Attack', 'Hurt', 'Sleep'), 'magikarp': ('Attack', 'Hurt', 'Sleep'),
               'rapidash': ('Attack',)}
species_by_id = {i: p['id'] for i, p in enumerate(PARTNERS)}
species_by_id.update(lamp='ampharos', marill='marill')
# The story aliases above (lamp, marill) are separate keys. The open world always asks for
# wild_<form>, so every form that is not a partner's first stage needs its own entry.
partner_ids = {p['id'] for p in PARTNERS}
for species in WORLD['forms']:
    if species not in partner_ids:
        species_by_id['wild_'+species] = species
for ident, species in species_by_id.items():
    base = ASSETS/'pokemon'/species
    FILES['/credits/'+species] = base/'credits.txt'
    anims = {a.findtext('Name'): a for a in ET.parse(base/'AnimData.xml').findall('./Anims/Anim')}
    for name, anim in anims.items():
        source = anim.findtext('CopyOf', name)
        anim = anims[source] if source in anims else anim
        file = base/(source+'-Anim.png')
        # Ampharos's tail swing (Shoot) and closed eyes (Sleep) are only for the one at the
        # lighthouse (web/dragon.js).
        extra = (name in STORY_ANIMS.get(species, ()) or ident == 'lamp'
                 and name in ('Shoot', 'Sleep'))
        if (name not in ('Walk', 'Idle') and not extra) or not file.exists():
            continue
        key = str(ident)+name
        FILES['/'+key+'.png'] = file
        sprites[key] = [int(anim.findtext(k)) for k in ('FrameWidth', 'FrameHeight')]
        sprites[key].append(len(anim.findall('./Durations/Duration')))
