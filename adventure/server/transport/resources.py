"""Files shared by the local web server and the Pages build."""
from pathlib import Path
from creatures.roster import PARTNERS
from field.wild import WORLD
from stories import people
import xml.etree.ElementTree as ET

ROOT=Path(__file__).resolve().parents[2]
ASSETS=ROOT.parent/'assets'
FILES={'/':ROOT/'web/index.html','/build.js':ROOT/'web/build.js','/game.js':ROOT/'web/game.js','/popup.js':ROOT/'web/popup.js','/art.js':ROOT/'web/art.js',
       '/life.js':ROOT/'web/life.js','/school.js':ROOT/'web/school.js','/north.js':ROOT/'web/north.js','/valley.js':ROOT/'web/valley.js','/places.js':ROOT/'web/places.js','/field.js':ROOT/'web/field.js','/world.js':ROOT/'web/world.js','/core.js':ROOT/'web/core.js','/signs.js':ROOT/'web/signs.js','/direct.js':ROOT/'web/direct.js',
       '/style.css':ROOT/'web/style.css','/couch.html':ROOT/'web/couch.html','/arena-seat.html':ROOT/'web/arena-seat.html','/couch.js':ROOT/'web/couch.js','/pad.js':ROOT/'web/pad.js','/shared-hand.js':ROOT/'web/shared-hand.js','/ceremony.js':ROOT/'web/ceremony.js',
       '/emotes.js':ROOT/'web/emotes.js','/audio.js':ROOT/'web/audio.js','/story_music.js':ROOT/'web/story_music.js','/battle_intro.js':ROOT/'web/battle_intro.js','/modes.js':ROOT/'web/modes.js','/talk.js':ROOT/'web/talk.js','/roadworks.js':ROOT/'web/roadworks.js','/warmup.js':ROOT/'web/warmup.js','/fx.js':ROOT/'web/fx.js','/skills.js':ROOT/'web/skills.js','/shop.js':ROOT/'web/shop.js','/fishing.js':ROOT/'web/fishing.js','/swimmers.js':ROOT/'web/swimmers.js','/fog_art.js':ROOT/'web/fog_art.js','/map_detail.js':ROOT/'web/map_detail.js','/map_props.js':ROOT/'web/map_props.js','/actions.js':ROOT/'web/actions.js','/palette.js':ROOT/'web/palette.js','/terrain.js':ROOT/'web/terrain.js','/terrain_worker.js':ROOT/'web/terrain_worker.js','/flora.js':ROOT/'web/flora.js','/dragon.js':ROOT/'web/dragon.js','/people.js':ROOT/'web/people.js','/titles.js':ROOT/'web/titles.js','/bay.js':ROOT/'web/bay.js','/bay_art.js':ROOT/'web/bay_art.js','/tv.css':ROOT/'web/tv.css','/tiles.png':ASSETS/'terrain/punyworld-overworld-tileset.png','/weather.js':ROOT/'web/weather.js','/town.js':ROOT/'web/town.js','/town_art.js':ROOT/'web/town_art.js','/town_rooms.js':ROOT/'web/town_rooms.js','/town_games.js':ROOT/'web/town_games.js','/gyms.js':ROOT/'web/gyms.js','/speakers.js':ROOT/'web/speakers.js','/town_shared.js':ROOT/'web/town_shared.js','/speakers.css':ROOT/'web/speakers.css','/mounts.js':ROOT/'web/mounts.js','/gear_art.js':ROOT/'web/gear_art.js','/trainer_art.js':ROOT/'web/trainer_art.js','/steeds.js':ROOT/'web/steeds.js'}
WORLD['people']=people.catalog()
for atlas in ('world-houses.png','world-landscape.png'):
    FILES['/'+atlas]=ROOT/'web'/atlas
for track in ['menu','battle','battle_hard']:
    FILES['/'+track+'.mp3']=ASSETS/'audio/music'/(track+'.mp3')
if not (ASSETS/'pokemon/pikachu/AnimData.xml').is_file():
    raise RuntimeError('The story adventure needs the optional art package. Run: python3 tools/install_art.py <path-or-url>')
BUNDLE=ROOT.parent/'build/prologue-battle'
for ext in ['html','js','wasm','pck','audio.worklet.js','audio.position.worklet.js']:
    FILES['/arena/index.'+ext]=BUNDLE/('index.'+ext)
sprites={}
# 剧情里要用到的其他动作；其余形态只带走路和待机，省下载。
STORY_ANIMS={'ninetales':('HitGround',),'gengar':('Pain','HitGround'),'snorlax':('Sleep',),'gyarados':('Attack','Hurt','Sleep'),'magikarp':('Attack','Hurt','Sleep'),'rapidash':('Attack',)}
species_by_id={i:p['id'] for i,p in enumerate(PARTNERS)}
species_by_id.update(lamp='ampharos',marill='marill')
# The story aliases above (lamp, marill) are separate keys. The open world always asks for
# wild_<form>, so every form that is not a partner's first stage needs its own entry.
partner_ids={p['id'] for p in PARTNERS}
for species in WORLD['forms']:
    if species not in partner_ids:
        species_by_id['wild_'+species]=species
for ident,species in species_by_id.items():
    base=ASSETS/'pokemon'/species
    FILES['/credits/'+species]=base/'credits.txt'
    anims={a.findtext('Name'):a for a in ET.parse(base/'AnimData.xml').findall('./Anims/Anim')}
    for name,anim in anims.items():
        source=anim.findtext('CopyOf',name)
        anim=anims[source] if source in anims else anim
        file=base/(source+'-Anim.png')
        # 电龙的甩尾巴（Shoot）和闭眼（Sleep）只给灯塔下那只用（web/dragon.js）。
        extra=name in STORY_ANIMS.get(species,()) or ident=='lamp' and name in ('Shoot','Sleep')
        if (name not in ('Walk','Idle') and not extra) or not file.exists():continue
        key=str(ident)+name
        FILES['/'+key+'.png']=file
        sprites[key]=[int(anim.findtext(k)) for k in ('FrameWidth','FrameHeight')]
        sprites[key].append(len(anim.findall('./Durations/Duration')))
