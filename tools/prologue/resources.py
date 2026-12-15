"""Files shared by the local web server and the Pages build."""
from pathlib import Path
from roster import PARTNERS
import xml.etree.ElementTree as ET

ROOT=Path(__file__).resolve().parent
ASSETS=ROOT.parent.parent/'assets'
FILES={'/':ROOT/'web/index.html','/game.js':ROOT/'web/game.js','/art.js':ROOT/'web/art.js',
       '/direct.js':ROOT/'web/direct.js',
       '/style.css':ROOT/'web/style.css','/tiles.png':ASSETS/'terrain/punyworld-overworld-tileset.png'}
for track in ['menu','battle','battle_hard']:
    FILES['/'+track+'.mp3']=ASSETS/'audio/music'/(track+'.mp3')
BUNDLE=ROOT.parent.parent/'build/prologue-battle'
for ext in ['html','js','wasm','pck','audio.worklet.js','audio.position.worklet.js']:
    FILES['/arena/index.'+ext]=BUNDLE/('index.'+ext)
sprites={}
species_by_id={i:p['id'] for i,p in enumerate(PARTNERS)}
species_by_id.update(lamp='ampharos',marill='marill')
for ident,species in species_by_id.items():
    base=ASSETS/'pokemon'/species
    FILES['/credits/'+species]=base/'credits.txt'
    for anim in ET.parse(base/'AnimData.xml').findall('./Anims/Anim'):
        name=anim.findtext('Name')
        file=base/(name+'-Anim.png')
        if name not in ('Walk','Idle') or not file.exists():continue
        key=str(ident)+name
        FILES['/'+key+'.png']=file
        sprites[key]=[int(anim.findtext(k)) for k in ('FrameWidth','FrameHeight')]
        sprites[key].append(len(anim.findall('./Durations/Duration')))
