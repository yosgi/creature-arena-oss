"""Every page of the journal has words: never undefined, NaN, null or an entry that is only a number.
The states are those of the stage scenes of the maps up to the bay, in every language."""
import contextlib
import io
import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

from i18n.catalog import languages, translate
from picture import WEB
from transport.static_data import DATA, INFO, localized
from world.places import SPOTS

TOOLS = Path(__file__).resolve().parents[1]/'tools/stage'
PAGE = """
  import {el,read} from %s
  const url=%s, D=read(%s), none=()=>{}
  globalThis.location={href:'http://localhost/',search:'',pathname:'/',protocol:'http:',host:'localhost'}
  globalThis.localStorage={getItem:k=>k==='prologue.language'?D.language:null,setItem:none,removeItem:none}
  globalThis.fetch=async u=>({ok:true,json:async()=>D.files[/i18n\\/(.*)\\.json/.exec(u)?.[1]]})
  // What the page writes, wherever it does.
  let written=[]
  const El=el('x').constructor
  for(const k of ['innerHTML','textContent'])Object.defineProperty(El.prototype,k,{get(){return this['_'+k]??''},set(v){this['_'+k]=v;written.push(String(v))}})
  El.prototype.insertAdjacentHTML=function(_,v){written.push(String(v))}
  const make=document.createElement.bind(document)
  document.createElement=t=>{const e=make(t);for(const k of ['innerHTML','textContent'])delete e[k];return e}
  const I=p=>import(url+p), [W,C,G,L]=await Promise.all(['world.js','field/context.js','field/guide.js','i18n.js'].map(I))
  const art=new Proxy({imgs:{},bake:()=>({}),rnd:()=>.5,loadWild:async()=>{}},{get:(o,k)=>k in o?o[k]:none})
  W.initWorld(D.info,art)
  for(const id of ['guideBody','discoveries','sheetBody'])for(const k of ['innerHTML','textContent'])delete el(id)[k]
  const bad=[], text=h=>h.replace(/<[^>]*>/g,' ')
  let pages=0
  for(const [name,me,view] of D.views){
    W.enterRegion(view.players[me].region,D.maps[view.players[me].region]); C.setState(view,me)
    const met=Object.keys(W.index.people).filter(key=>view.scene.trip.people?.[key]?.length)
    for(const tab of ['next','friends','eggs','memory',...met.length?met:['people']]){
      // Of the people one is shown at a time, whoever the cursor is on.
      const tile=el('tile'), info=el('info'); tile.dataset={key:'person-'+tab}
      el('guideBody').querySelector=q=>q==='.paths'?el('paths'):!met.includes(tab)?null:q==='.personTile'?tile:q==='#personInfo'?info:null
      el('guideBody').querySelectorAll=q=>q==='.eggCard canvas'?view.scene.trip.eggs.found.map(()=>({isConnected:false})):[]
      written=[]; G.guide(met.includes(tab)?'people':tab); pages++
      // The list has the four nearest places; here come all the others as well.
      const trip=view.scene.trip, spots=trip.spots
      for(let n=0;tab==='next'&&n<spots.length;n+=4){trip.spots=spots.slice(n,n+4);G.guide(tab)}
      trip.spots=spots
      const all=written.join(' '), wrong=/undefined|NaN|null|\\[object|\\{\\w+\\}/.exec(all)
      if(wrong)bad.push([name,tab,wrong[0],text(all.slice(Math.max(0,wrong.index-60),wrong.index+80))])
      for(const [,line] of all.matchAll(/<(?:p|strong|h4|li)>([^]*?)<\\/(?:p|strong|h4|li)>/g))
        if(!/\\p{L}/u.test(text(line))&&text(line)!=='？？？') // a mount nobody has met yet
          bad.push([name,tab,'no words',text(line)])
    }
  }
  console.log(JSON.stringify([L.language,pages,bad.slice(0,12)]));process.exit(0)
"""

HOLE = r'\b(undefined|NaN|null|None|nan)\b|\{\w+[|}]|\[object'


def stage():
    sys.path.insert(0, str(TOOLS))
    try:
        import server
    finally:
        sys.path.remove(str(TOOLS))
    return server.Stage({'rooms': {}})


class JournalWords(unittest.TestCase):
    maxDiff = None

    @classmethod
    def setUpClass(cls):
        folder = tempfile.TemporaryDirectory()
        cls.addClassCleanup(folder.cleanup)
        cls.enterClassContext(mock.patch.dict(os.environ, PROLOGUE_DATA=folder.name))
        s, cls.views = stage(), []
        scenes = s.scenes()
        for name in sorted(scenes):
            with contextlib.redirect_stdout(io.StringIO()):
                s.solo = False
                s.new()
                try:
                    scenes[name](s)
                except SystemExit:  # the egg of the tests has to be asked for
                    continue
            for i in range(1 if s.solo else 2):
                if s.f.fights[i] or s.f.results[i]:
                    continue
                if name == 'bay-ready':  # as the jump to a map once left it
                    s.f.flags['road'] = '1'
                view = s.room.game.view(i)
                view['scene']['trip']['marks'] = [[0, 9, 9], [0, 9, 9]]  # the friend's mark is on the page too
                cls.views.append([name, i, view])

    def read(self, language):
        views = json.loads(json.dumps(translate(self.views, language)))
        regions = {v['players'][i]['region'] for _, i, v in views}
        data = dict(language=language, views=views, info=INFO[localized('info.json', language)],
                    maps={z: DATA[localized('region-%d.json' % z, language)] for z in regions},
                    files={k[5:-5]: v for k, v in DATA.items() if k.startswith('i18n/')})
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp)/'data.json'
            path.write_text(json.dumps(data, default=str))
            js = PAGE % (json.dumps((Path(__file__).parent/'fake_page.js').as_uri()),
                         json.dumps(WEB.as_uri()+'/'), json.dumps(str(path)))
            got = subprocess.run(['node', '--input-type=module', '-e', js], capture_output=True, text=True, timeout=240)
        self.assertEqual('', got.stderr[-2500:])
        return json.loads(got.stdout)

    def test_every_page_in_every_language(self):
        for language in languages():
            with self.subTest(language):
                found, pages, bad = self.read(language)
                self.assertEqual(language, found)
                self.assertGreaterEqual(pages, 5*len(self.views))
                self.assertEqual([], bad)

    def test_nothing_the_server_sends_has_a_hole(self):
        """Cards, tips, talks, goals and notices: whatever a page gets to show."""
        def texts(value):
            if isinstance(value, dict):
                for x in value.values():
                    yield from texts(x)
            elif isinstance(value, (list, tuple)):
                for x in value:
                    yield from texts(x)
            elif isinstance(value, str):
                yield value
        for language in languages():
            for name, _, view in translate(self.views, language):
                for text in texts(view):
                    self.assertNotRegex(text, HOLE, (language, name))

    def test_every_kind_of_place_has_a_word(self):
        got = subprocess.run(['node', '--input-type=module', '-e', 'const {tags}=await import(%s);console.log(JSON.stringify(Object.keys(tags)))'
                              % json.dumps((WEB/'field/context.js').as_uri())], capture_output=True, text=True, timeout=60)
        self.assertEqual(set(), {row['kind'] for row in SPOTS.values()}-set(json.loads(got.stdout)))


if __name__ == '__main__':
    unittest.main()
