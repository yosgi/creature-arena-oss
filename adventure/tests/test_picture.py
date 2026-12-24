"""The whole picture as the couch draws it (tests/picture.py): which half writes what, and that a
name this page does not know yet never breaks the picture."""
import json
import subprocess
import unittest

from activities.map_play import SPOTS
from picture import WEB, draw, game
from world.regions import MAPS, Z, center


# A room is painted a few milliseconds in each frame; until then only its dark is shown.
PAINTED = """
  for(let n=0;n<900&&!W.takenNow().rects.length;n++)couch([D.at,[D.at[0]+24,D.at[1]]],{},1)
"""
HINTS = """
  const prompts=['F 坐下\\n长椅','K 看看\\n木桩'], says=who=>who.map(q=>q.map(x=>x[0]).filter(x=>['长椅','木桩','甲在说','乙在说','远处的人在说'].includes(x)).sort())
"""


class Couch(unittest.TestCase):
    TALL_THINGS = 'rocky_shore'

    def talk(self):
        g = game()
        f = g.field
        f.speech[:] = [['甲在说', 1, f.now+30, None], ['乙在说', 2, f.now+30, None]]
        return g

    def test_one_picture_says_everything_in_both_layers_and_a_split_one_each_in_its_half(self):
        both = ['乙在说', '木桩', '甲在说', '长椅']
        got = draw(self.talk(), HINTS+"""
          const at=[600,400]
          out([[0,0],[.3,0],[0,-.7],[.6,.6],[1.5,0],[60,0],[0,60],[400,0],[0,300],[-300,200]].map(([u,v])=>says(couch([at,[at[0]+u,at[1]+v]],{prompts}))))""")
        self.assertEqual([[both, both]]*7+[[['甲在说', '长椅'], ['乙在说', '木桩']]]*3, got)

    def test_both_layers_of_one_picture_write_at_the_same_place(self):
        got = draw(self.talk(), HINTS+"""
          const bad=[]
          for(let n=0;n<200;n++){const a=[600+n*.37,400+n*.21], [p,q]=couch([a,[a[0]+Math.sin(n)*90,a[1]+Math.cos(n*.7)*50]],{prompts},1)
            if(JSON.stringify(p)!==JSON.stringify(q))bad.push(n)}
          out(bad)""")
        self.assertEqual([], got)

    def test_a_hint_leaves_room_for_what_its_trainer_says(self):
        # Large interface, on a bench, one above the other: the bench leaves no room above.
        got = draw(self.talk(), HINTS+"""
          document.documentElement.classList.contains=k=>k==='big-text'
          const controls=v=>[[0,0,70,110],[250,0,320,110]].map(([a,b,d,e])=>[v.x+a,v.y+b,v.x+d,v.y+e])
          const x=7*24+12, y=8*24+30, size=[320,180], focus=[{pick:{id:{play:'bench'},at:[7,8]}},null], over=[]
          for(const dx of [0,60,200]) for(const dy of [150,264,400]) {
            const at=[[x+240*(dx>0),y],[x+240*(dx>0)+dx,y+dy]]
            couch(at,{prompts,controls,focus,size},40)
            const own=couch(at,{prompts,controls,focus,size},1)[0], find=w=>own.find(q=>q[0]===w), hint=find('长椅'), say=find('甲在说')
            if(Math.abs(hint[2]-say[2])<20 && Math.abs(hint[1]-say[1])<60) over.push([dx,dy,hint,say])
          }
          out(over)""")
        self.assertEqual([], got)

    def test_a_hint_stays_with_its_trainer_at_every_thing_of_a_map(self):
        # rock_beacon and lake_scope are tall: over them the hint was 60 px above the head.
        for zone in ('starfall_lake', self.TALL_THINGS, 'moonview_cave'):
            spots = [(k, s['at'], s['name']) for k, s in SPOTS.items() if s['z'] == Z(zone)]
            got = draw(game(zone, (spots[0][1], spots[0][1])), """
              const res=[]
              for(const [id,[i,j],name] of %s) for(const size of [[450,270],[320,180]]) for(const friend of [[60,0],[48,24]]) {
                const x=i*24+12, y=j*24+12
                now+=2
                const q=couch([[x,y],[x+friend[0],y+friend[1]]],{prompts:['F 看看\\n'+name,null],focus:[{pick:{id:{play:id},at:[i,j-1]}},null],size},4)[0].find(q=>q[0]===name)
                if(!q || q[2]-y<-70 || q[2]-y>40 || Math.abs(q[1]-x)>90) res.push([id,size,friend,q&&[q[1]-x,q[2]-y]])
              }
              out(res)""" % json.dumps(spots))
            self.assertEqual([], got, zone)

    def test_a_hint_keeps_clear_of_the_buttons_and_of_the_people_of_the_place(self):
        got = draw(self.talk(), HINTS+"""
          for(const v of D.view)v.scene.trip.bond={...v.scene.trip.bond,say:[null,null]}
          const at=[[600,400],[900,700]], find=(cam={})=>{now+=9;return couch(at,{prompts:[prompts[0],null],...cam},6)[0].find(q=>q[0]==='长椅')}
          const free=find(), [,u,v]=free, half=30
          // a button of the page exactly there, then somebody of the town
          const button=find({controls:view=>[[u-half,v-12,u+half,v+6]]})
          const who=D.view[0].scene.people, i=Math.round((u-12)/24), j=Math.round((v+10)/24)
          for(const view of D.view)view.scene.people=[['x','某人',3,i,j,'',0,0]]
          const person=find()
          out([button,person].map(q=>Math.abs(q[1]-u)<half&&Math.abs(q[2]-v)<9))""")
        self.assertEqual([False, False], got)

    def test_both_halves_move_alike_after_one_was_away(self):
        got = draw(game(), HINTS+"""
          const controls=v=>[[v.x,v.y,v.x+v.w,v.y+v.h*.4]], at=[[600,400],[640,410]]
          const one={...D.view[0],players:D.view[0].players.map((p,i)=>({...p,pos:at[i]}))}
          for(let n=0;n<40;n++){now+=1/60;W.frame(now,[{me:0,s:one}]);W.drawView(canvas(),one,0,450,270,now,{split:true,defer:true,pts:at,tags:['1P','2P'],focus:[null,null],controls})}
          couch(at,{prompts,controls},1); const [p,q]=[0,1].map(i=>L.takenIn(i)[0]) // the button, where each camera has it
          out(p[0]===q[0]&&p[1]===q[1])""")
        self.assertTrue(got)

    def test_after_a_walk_apart_both_layers_agree_again(self):
        got = draw(self.talk(), HINTS+"""
          const bad=[]; let whole=0
          for(let n=0;n<=360;n++){const d=20+Math.abs(180-n)*2, a=[600,400], b=[600+d,400+d*.3], [p,q]=couch([a,b],{prompts,focus:[null,null]},1)
            if(says([p])[0].length>3 && ++whole && JSON.stringify(p)!==JSON.stringify(q))bad.push(n)}
          out([bad,whole>50])""")
        self.assertEqual([[], True], got)

    def test_a_line_of_an_egg_scene_is_never_lost(self):
        def scene(data):
            for view in data['view']:
                view['scene']['trip']['eggs']['scene'] = dict(id=1, sounds=[], says=[[1, 'x', '远处的人在说', None]],
                                                              cast=dict(x=dict(at=[0, 0], look=3, face=0)))
        got = draw(game(), HINTS+"""
          const at=[[600,400],[1000,400]], egg=(x,y)=>{for(const v of D.view)v.scene.trip.eggs.scene.cast.x.at=[x,y];return says(couch(at)).map(q=>q.length)}
          out([egg(560,420),egg(1040,420),egg(600,800),egg(800,400),egg(100,400)])""", scene)
        # beside the first, beside the second, in neither half (three times)
        self.assertEqual([[1, 0], [0, 1], [1, 1], [1, 1], [1, 1]], got)
        # The buttons of the page push both cameras, and each half knows what the other one shows.
        got = draw(game(), HINTS+"""
          const at=[[600,400],[1000,400]], controls=v=>[[v.x,v.y,v.x+v.w,v.y+v.h*.4]], bad=[], shown=new Set()
          couch(at,{controls},60)
          for(let y=200;y<620;y+=14){
            for(const v of D.view)v.scene.trip.eggs.scene.cast.x.at=[1000,y]
            const [a,b]=says(couch(at,{controls},30)).map(q=>q.length), sees=L.sees(1000,y) // asked for the second half, drawn last
            shown.add(sees)
            if(b!==1 || a!==(sees?0:1))bad.push([y,sees,a,b])}
          out([bad,shown.size])""", scene)
        self.assertEqual([[], 2], got)


class Page(unittest.TestCase):
    def test_the_page_asks_for_every_sound_and_for_touch(self):
        # What only runs in a browser: the calls themselves.
        field = (WEB/'field.js').read_text(encoding='utf-8')
        for part in ('bond', 'egg'):
            self.assertRegex(field, r'(?m)^  %s\.sounds\(s,me,beep\)$' % part)
        self.assertRegex((WEB/'game/walking.js').read_text(encoding='utf-8'), r'(?m)^watchTouch\(\)$')


class Night(unittest.TestCase):
    """What the picture passes on after dark: the lamps beside people, the edge of moonlight on
    creatures in the water, and the faces that a hint leaves free."""
    LAMPS = """
      const {fx}=await import(url+'world/catalog.js'), at=D.at, given=[]
      art.lampsOnPeople=on=>given.push(on&&on.lamps.length)
      // A room paints the light of a new hour piece by piece, one in each frame: the last frame counts.
      const shot=(minutes,quality)=>{given.length=0;fx.setQuality(quality);for(const v of D.view)v.scene.minutes=minutes;couch([at,[at[0]+40,at[1]]],{},20);return given.slice(-4)}
    """

    def test_lamps_light_people_in_a_street_and_are_put_out_again(self):
        g = game('maple_bridge', ((19, 24), (20, 24)))
        night, low, noon = draw(g, self.LAMPS+"out([shot(1320,'high'),shot(1320,'low'),shot(720,'high')])",
                                lambda data: data.update(at=list(center(19, 24))))
        # For each of the two layers: the lamps before the people, nothing after them.
        self.assertEqual([None, None], night[1::2])
        self.assertGreater(min(night[::2]), 1)
        self.assertEqual([None]*4, low)
        self.assertEqual([None]*4, noon)

    def test_lamps_light_people_in_a_room_in_low_quality_too(self):
        g = game('room.bakery', ((8, 7), (9, 7)))
        night, noon = draw(g, PAINTED+self.LAMPS+"out([shot(1320,'low'),shot(720,'low')])",
                           lambda data: data.update(at=list(center(8, 7))))
        self.assertGreater(min(night[::2]), 0)
        self.assertEqual([[None, None], [None]*4], [night[1::2], noon])

    def test_the_moon_draws_an_edge_on_whoever_swims_beside_you(self):
        def swimmer(data):
            row = [1, 'marill', 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, True]
            for view in data['view']:
                view['scene']['wild'] = [row]
        got = draw(game(), """
          const {RIM}=await import(url+'moon_rim.js'), at=[600,400], look=minutes=>{
            for(const v of D.view){v.scene.minutes=minutes;v.scene.wild[0][2]=at[0]+30;v.scene.wild[0][3]=at[1]}
            let n=0; const made=document.createElement
            document.createElement=()=>{const s=made();s.getContext=()=>new Proxy({},{get:(o,k)=>k==='canvas'?s:canvas()[k],set:(o,k,v)=>{if(k==='fillStyle'&&v===RIM)n++;return true}});return s}
            couch([at,[at[0]+40,at[1]]],{},3); document.createElement=made
            return n}
          for(const name of Object.values((await import(url+'world/catalog.js')).ids)) for(const k of ['Idle','Walk']) art.imgs[name+k]={width:32,height:32,bounds:{mid:16,bottom:30,width:20,height:20}}
          art.sheets=new Proxy({},{get:()=>[32,32,1]})
          out([look(720),look(1320)>0])""", swimmer)
        # Pale copies are made at night; by day nobody asks for them.
        self.assertEqual([0, True], got)

    def test_a_hint_leaves_the_faces_of_a_shop_free(self):
        """People who stand in a room, who serves there, and both at a change of shift, when they
        walk: a face counts fully. Whoever strolls past a hint does not chase it away."""
        got = draw(game('room.bakery', ((8, 7), (9, 7))), PAINTED+"""
          const at=D.at, [i,j]=[10,5], [x,y]=[i*24+12,j*24+12]
          const faces=(people,more)=>{for(const v of D.view)Object.assign(v.scene,{people,keeper:null,leaving:null,gait:null},more)
            couch([at,[at[0]+24,at[1]]],{},1)
            return W.takenNow().rects.some(r=>r[4]===3&&r[0]<=x-9&&r[2]>=x+9&&r[1]<=y-20&&r[3]>=y-13)}
          const who=[3,'麦子',3,i,j,0,'plain'], staff=['面团',1,'plain',i,j,'早']
          out([faces([[...who,false]]),faces([[...who,true]]),faces([],{keeper:staff}),faces([],{leaving:staff}),
            faces([[...who,true]],{gait:[0,true,true]}),faces([])])""", lambda data: data.update(at=list(center(8, 7))))
        self.assertEqual([True, False, True, True, True, False], got)


class Unknown(unittest.TestCase):
    """The server may be newer than an open page: whatever it names, the rest is still drawn."""
    SWAP = """
      const F=D.info.field, paths=new Set(), at=D.at
      const parts=()=>({map:D.map,view:D.view,look:F.looks[D.z]||{}})
      const walk=(o,p)=>{for(const [k,v] of Object.entries(o)){const q=p.concat(Array.isArray(o)&&o.length>2&&o.every(x=>typeof x===typeof o[0])?'*':k)
        if(typeof v==='string')paths.add(q.join('/'));else if(v&&typeof v==='object')walk(v,q)}}
      walk(parts(),[])
      const swap=(o,[k,...rest])=>{if(o&&typeof o==='object')for(const q of k==='*'?Object.keys(o):[k]){if(rest.length)swap(o[q],rest);else if(typeof o[q]==='string')o[q]='not_known_yet'}}
      const keep=JSON.stringify(parts()), bad=[]
      const shot=what=>{try{W.resetWorld();for(const i of [0,1])W.enterRegion(D.z,D.map,i);couch([at,[at[0]+40,at[1]]])}catch(e){bad.push([what,e.stack.split('\\n').slice(0,2).join()])}}
      shot('')
      for(const p of paths){if(/rows|text|title/.test(p))continue
        const d=JSON.parse(keep);swap(d,p.split('/'));D.map=d.map;D.view=d.view;if(F.looks[D.z])F.looks[D.z]=d.look
        shot(p)}
      out([paths.size>20,bad])
    """

    def place(self, z):
        rows = MAPS[z]['rows']
        spot = next((x, y) for y in range(len(rows)//2, len(rows)) for x in range(len(rows[0])//2, len(rows[0]))
                    if rows[y][x] in '.,=+')
        g = game()
        for p in g.players:
            p.update(region=z, pos=list(center(*spot)))
        return g, center(*spot)

    def test_every_name_of_a_map_and_its_state(self):
        homes = [Z(name) for name in ('starfall_lake', 'white_sand', 'room.homing_tent')]
        gyms = [z for z, m in enumerate(MAPS) if m.get('gym')]
        home = next(z for z, m in enumerate(MAPS) if m.get('item') and not m.get('gym') and z not in homes)
        for z in [*homes, home, *gyms]:
            with self.subTest(z):
                g, at = self.place(z)
                self.assertEqual([True, []], draw(g, self.SWAP, lambda data: data.update(at=at)))

    def test_scenes_and_things_of_eggs(self):
        g, at = self.place(Z('starfall_lake'))
        got = draw(g, """
          const M=await import(url+'maps/index.js'), bad=[], at=D.at, cell=at.map(v=>Math.floor(v/24))
          const props=[...Object.keys(M.all('eggs')),'new.prop'].map(k=>[k,...cell,'not_known_yet',false])
          const who={at,face:0}, cast={a:{...who,form:'not_known_yet'},b:{...who,look:999,outfit:'not_known_yet'},c:{...who,look:3,pose:['not_known_yet',1,2],emote:99}}
          for(const [n,eggs] of [...props.map(p=>[p[0],{props:[p]}]),['cast',{scene:{id:1,sounds:[],cast,says:[[1,'nobody','甲'],[2,'c','',99]]}}]]) {
            for(const v of D.view)v.scene.trip.eggs={...v.scene.trip.eggs,...eggs}
            try{couch([at,[at[0]+40,at[1]]])}catch(e){bad.push([n,e.stack.split('\\n').slice(0,2).join()])}
          }
          out(bad)""", lambda data: data.update(at=at))
        self.assertEqual([], got)

    def test_a_mount_and_its_riders(self):
        z = Z('starfall_lake')
        g, at = self.place(z)
        for seat, p in enumerate(g.players):
            p['ride'] = dict(form='lapras', ph='ride', v=0, seat=seat)
        got = draw(g, """
          const bad=[], at=D.at, keep=JSON.stringify(D.view), more={wearColors:()=>({}),stowed:x=>x,previewTrainer:none}
          Object.assign(art.imgs,{}); for(const k in more)art[k]=more[k]
          for(const [key,v] of [['',0],['form','not_known_yet'],['form','gyarados'],['ph','not_known_yet'],['seat',7]]){
            D.view=JSON.parse(keep); if(key)for(const w of D.view)for(const p of w.players)p.ride[key]=v
            try{couch([at,at],{},4)}catch(e){bad.push([key,v,e.stack.split('\\n').slice(0,3).join()])}}
          out(bad)""", lambda data: data.update(at=at))
        self.assertEqual([], got)

    def test_the_worker_goes_on_after_a_sprite_it_does_not_know(self):
        script = """
          const said=[];globalThis.onmessage=null;globalThis.postMessage=m=>said.push([m.prop,!!m.data]);await import(%s)
          onmessage({data:{prop:'not_known_yet',v:0}});onmessage({data:{prop:'bench',v:0}});console.log(JSON.stringify(said))
        """ % json.dumps((WEB/'terrain_worker.js').as_uri())
        got = subprocess.run(['node', '--input-type=module', '-e', script], capture_output=True, text=True, timeout=60)
        self.assertEqual([['not_known_yet:0', False], ['bench:0', True]], json.loads(got.stdout or got.stderr))
