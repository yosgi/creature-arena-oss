"""web/tide.js: the gestures go with the words on the page, and everybody in a scene hears it."""
import json
import subprocess
import unittest
from pathlib import Path
from types import SimpleNamespace

import test_tide_story as story
from test_arrival import page
from rooms.session import Adventure
from world.regions import MAPS, TOWN, center

WEB = Path(__file__).resolve().parents[1]/'web'


def node(script, data=None):
    code = '''globalThis.localStorage={getItem:()=>null,setItem(){}};
      const T=await import(%s), D=%s;%s''' % (json.dumps((WEB/'tide.js').as_uri()), json.dumps(data), script)
    out = subprocess.run(['node', '--input-type=module', '-e', code], capture_output=True, text=True, check=True)
    return json.loads(out.stdout)


class TideViewTest(unittest.TestCase):
    setup_game = story.TideStoryTest.setup_game
    resolve = story.TideStoryTest.resolve
    watch = story.TideStoryTest.watch

    def pages(self):
        """Every panel of these scenes in every state that has other words: (name, view, lines)."""
        done = dict(accepted=True, met=True, heard=True, choice=['give', 'give'])
        kept = dict(done, choice=['keep', 'keep'])
        for name, key, state in (
                ('opening', 'tide_opening', {}), ('ask', 'tide_quest', {}), ('errand', 'tide_quest', dict(accepted=True)),
                ('thanks', 'tide_quest', done), ('meet', 'lamplight', dict(accepted=True)),
                ('back', 'lamplight', dict(accepted=True, met=True, heard=True)), ('reveal', 'tide_reveal', done),
                ('fed', 'tide_outcome', done), ('kept', 'tide_outcome', kept), ('photo', 'dragon_photo', done),
                ('photo kept', 'dragon_photo', kept), ('print', 'dragon_print', done), ('letter', 'tide_letter', done),
                ('again', 'tide_letter', dict(done, asked=0)), ('same', 'tide_letter_same', done),
                ('leave', 'tide_departure', done)):
            f = self.setup_game()
            f.tide_story.update(state)
            f.players[0].update(region=story.TOWN, pos=story.center(21, 38))
            f.players[1].update(region=story.TOWN, pos=story.center(23, 38))
            f.tide_open(0, key)
            view = f.trip_view(0)
            yield (name, key, dict(tide=view['tide'], spots=view['spots']),
                   [row['speaker'] for row in f.actions(0)['dialogue']])

    def test_a_thought_belongs_to_whoever_speaks(self):
        pages = list(self.pages())
        cues = node('''
          console.log(JSON.stringify(D.map(([name,spot,trip,who],n)=>who.map((w,line)=>
            T.begin(trip,[{spot,line,who:w}],[[500,900],[560,900]],n*10+line).cue))))''', pages)
        poses = {'tie', 'jog', 'hop', 'wave', 'yawn', 'kneel', 'page', 'show'}
        thought = {}
        for (name, _, _, who), rows in zip(pages, cues):
            self.assertEqual(len(who), len(rows))
            for line, (speaker, cue) in enumerate(zip(who, rows)):
                for seat, player in (('A', '甲'), ('B', '乙')):
                    held = cue.get(seat, [])
                    for k in {held} if isinstance(held, str) else set(held):
                        if k not in poses:
                            self.assertEqual(player, speaker, (name, line, k))
                            thought.setdefault(name, set()).add(k)
                if 'who' in cue:
                    self.assertNotEqual('旁白', speaker, (name, line))
                    thought.setdefault(name, set()).add(cue['who'])
        self.assertEqual({'loaf'}, thought['ask'])
        self.assertEqual({'loaf'}, thought['kept'])
        self.assertNotIn('errand', thought)
        self.assertNotIn('thanks', thought)  # he talks about something else
        self.assertIn('page', thought['again'])

    def test_both_online_and_one_screen_once(self):
        got = node('''
          const row=(tide,first)=>({players:[{region:7,...first},{region:7}],scene:{trip:{tide}}})
          const play=(seats,me,couch)=>{const heard=[],at=50+Math.random()
            T.sounds(row(null),99.9,me,()=>{},couch) // the page is running already
            for(let k=0;k<60;k++)T.sounds(row({now:50+k*.1,scene:{kind:'shoot',seats,at}}),100+k*.1,me,c=>heard.push(c),couch)
            return heard.length}
          console.log(JSON.stringify([play([0,1],0,false),play([0,1],1,false),play([0],1,false),play([0,1],0,true),
            play([0,1],1,true),play([1],0,true),play([1],1,true)]))''')
        self.assertEqual([4, 4, 0, 4, 0, 4, 0], got)

    def test_the_second_seat_hears_its_own_scene_while_the_first_one_does_not_get_it(self):
        got = node('''
          let base=100 // every play comes long after the one before
          const play=(first,from=0)=>{const heard=[],at=(base+=100)+Math.random()/100
            if(!from)T.sounds({players:[{region:7,...first(0)},{region:7}],scene:{trip:{}}},base-.1,1,()=>{},true)
            for(let k=from;k<60;k++)T.sounds({players:[{region:7,...first(k)},{region:7}],
              scene:{trip:{tide:{now:base+k*.1,scene:{kind:'shoot',seats:[1],at}}}}},base+k*.1,1,c=>heard.push(c),true)
            return heard}
          console.log(JSON.stringify([play(()=>({region:3})),play(()=>({onMap:false})),play(()=>({offline:true})),
            play(()=>({onMap:true,offline:false})),play(k=>k<25?{}:{region:3}),play(()=>({region:3}),50)]))''')
        whole = ['ui', 'ui', 'ui', 'shutter']
        # The fifth leaves in the middle: the second page goes on from there. The last one came late.
        self.assertEqual([whole, whole, whole, [], whole[2:], []], got)

    def test_a_page_that_slept_or_has_just_come_plays_nothing_late(self):
        got = node('''
          let base=100 // every play comes long after the one before
          const play=(seen,from=-1)=>{const heard=[],at=(base+=100)+Math.random()/100
            for(let k=from;k<60;k++)if(seen(k))T.sounds({players:[{region:7},{region:7}],
              scene:{trip:{tide:{now:base+k*.1,scene:k<0?null:{kind:'shoot',seats:[0],at}}}}},base+k*.1,0,c=>heard.push(k),false)
            return heard.map(k=>Math.ceil(k/10))}
          // whole; asleep from 1.5 s to 3.4 s; came at .6 s, before the first cue; came at 3.4 s
          console.log(JSON.stringify([play(()=>true),play(k=>k<15||k>34),play(()=>true,6),play(()=>true,34)]))''')
        self.assertEqual([[2, 3, 4, 4], [2, 4], [2, 3, 4, 4], [4]], got)

    def test_a_page_knows_whether_the_other_trainer_sees_the_map(self):
        f = self.setup_game()
        room = SimpleNamespace(field=f, kind='field', players=f.players, solo=False, ready=[True, True],
                               revision=1, revision_for=lambda i: 1)
        def seen():
            return [p['onMap'] for p in Adventure.view(room, 1)['players']]
        self.assertEqual([True, True], seen())
        f.results[0] = dict(kind='wildResult', result='victory')
        self.assertEqual([False, True], seen())

    def test_the_hand_is_on_the_head_while_it_bows_with_its_eyes_shut(self):
        # Where the lowered head is, in pixels from its feet: to the right, and straight ahead.
        for pats, head in (([[0, 0, -1]], (13, 24)), ([[0, 0, 1]], (13, 24)), ([[0, 0, -1], [1, .8, 1]], (6, 14))):
            with self.subTest(pats):
                rows = node('''
                  const P=await import(%s), act={kind:'pet',at:5,age:0,pats:D,end:4.7}, drawn=[]
                  const art={imgs:{lampIdle:1,lampPet:1},rect(){},sprite:(...a)=>drawn.push(a)}, c=new Proxy({},{get:()=>()=>{},set:()=>true})
                  const out=[]
                  for(let t=0;t<4.7;t+=.1){drawn.length=0;P.drawDragon(art,c,act,0,0,t,0,1.6,true)
                    out.push([t,drawn[0][3],Math.floor(drawn[0][6]*10),D.map(([seat])=>P.pat(act,seat,t)?.hand)])}
                  console.log(JSON.stringify(out))''' % json.dumps((WEB/'dragon.js').as_uri()), pats)
                held = [row for row in rows if 1.6 < row[0] < 3.5]
                self.assertGreater(len(held), 15)
                self.assertGreater(len({json.dumps(row[3]) for row in held}), 2, 'it strokes')
                for t, face, frame, hands in held:
                    self.assertEqual(1, frame, 'it bows and shuts its eyes')
                    self.assertEqual({1: 2 if pats[0][2] < 0 else 6, 2: 0}[len(pats)], face)
                    for (_, _, side), (x, y) in zip(pats, hands):
                        # The hand is two pixels wide; the arm is no longer than 13.
                        self.assertLessEqual(abs(x), 13)
                        at = abs(side*(22 if len(pats) == 2 else 33)+x)
                        self.assertTrue(head[0] <= at <= head[1], (t, x, at))
                        self.assertTrue(20 <= 15-y <= 37, (t, y))
                self.assertEqual(0, rows[1][2], 'the head comes down after the hand went up')
                self.assertEqual([0, 1, 2, 0], [row[2] for n, row in enumerate(rows) if not n or rows[n-1][2] != row[2]])
                for row in rows:
                    if row[2] == 2:
                        self.assertFalse(any(row[3]), 'it looks at them when the hands have gone')

    def test_it_looks_at_every_loaf_before_it_shuts_its_eyes_and_bites(self):
        steps = node("""
          const H=await import(%s), out=[]
          for(let t=2.4;t<13.8;t+=.05){const b=T.bite(t);out.push([b.n,['up','SHUT','OPEN','BITE'][b.frame],b.whole,b.gone,b.up,b.dip])}
          console.log(JSON.stringify(out))""" % json.dumps((WEB/'dragon_head.js').as_uri()))
        self.assertEqual({0, 1, 2}, {s[0] for s in steps})
        for loaf in range(3):
            mine = [s for s in steps if s[0] == loaf]
            faces = [s[1] for n, s in enumerate(mine) if not n or mine[n-1][1] != s[1]]
            self.assertEqual(['OPEN', 'SHUT', 'BITE', 'SHUT', 'BITE', 'SHUT'], faces)
            self.assertTrue(all(s[2] and s[4] < 1 for s in mine if s[1] == 'OPEN'), 'the whole loaf is still on its way')
            self.assertTrue(all(s[1] != 'OPEN' for s in mine if not s[2]))
            self.assertEqual({0, 1}, {s[5] for s in mine if s[3]}, 'it chews the rest')

    def test_it_bends_down_to_those_who_sit_with_it(self):
        frames = node("""
          const out=[], art={imgs:{lampIdle:1,lampPet:1},glow(){},sprite:(...a)=>out.at(-1).push(a[4],Math.floor(a[6]*10))}
          const c=new Proxy({},{get:()=>()=>{},set:()=>true})
          for(let age=.1;age<5.6;age+=.1){out.push([]);T.begin({tide:{now:age,scene:{kind:'sit',at:0,seats:[0,1]}},spots:[{id:'lamplight',x:22,y:37}]},[],[[500,900],[560,900]],age);T.drawAmpharos(art,c,540,900,age,1.6,null)}
          console.log(JSON.stringify(out))""")
        low = [f[1] for f in frames if f[0] == 'Pet']
        self.assertEqual([2, 1], [n for k, n in enumerate(low) if not k or low[k-1] != n], 'it looks first, then shuts its eyes')
        self.assertEqual('Idle', frames[-1][0])

    def eaten(self, wait, then, ticks=150):
        """Fed, and after so many seconds something else begins. What every tick shows, each drawn as if the
        page had just been loaded: [seconds since then, scene, its age, moment, sheet, face, frame, loaves]."""
        f = self.setup_game()
        f.tide_story.update(accepted=True, met=True, heard=True, choice=['give', 'give'])
        f.panel, f.dragon_armed = [None, None], [False, False]
        x, y = center(*f.dragon_cell())
        for i, dx in ((0, -1), (1, 1)):
            f.players[i].update(region=TOWN, pos=[x+dx*36, y])
        f.tide_play('feed', [0, 1])
        fed = f.tide_scene['at']
        while f.now < fed+wait:
            f.tick(.05)
        f.panel = [None, None]
        begun, rows = f.now, []
        then(f)
        for _ in range(ticks):
            rows.append([round(f.now-begun, 2), f.tide_stage_view(TOWN), f.dragon_moment(), [list(q['pos']) for q in f.players]])
            f.tick(.05)
        spot = dict(id='lamplight', x=f.dragon_cell()[0], y=f.dragon_cell()[1])
        return node("""
          const R=await import(%s), out=[]
          globalThis.document={createElement:()=>({getContext:()=>({fillRect(){}})})}
          let sprite=null, pictures=[]
          const art={imgs:{lampIdle:1,lampPet:1,lampShoot:1,lampSleep:1},glow(){},rect(){},oval(){},line(){},hero(){},sprite:(...a)=>{sprite=a}}
          const c=new Proxy({},{get:(o,k)=>k==='drawImage'?p=>pictures.push([p.width,p.height].join()):k==='globalAlpha'?1:()=>{},set:()=>true})
          let t=1000
          for(const [since,tide,act,at] of D.rows){
            t+=100 // the clock of the page is set anew
            const x=D.spot.x*24+12,y=D.spot.y*24+12,objects=[]
            const s=T.begin({tide,spots:[{...D.spot,act}]},[],at,t)
            sprite=null;pictures=[]
            if(!R.drawDragon(art,c,act,x,y,t,0,1.6,false))T.drawAmpharos(art,c,x,y,t,1.6,null)
            T.things(art,c,objects,[],{x:x-400,y:y-300,w:800,h:600},t)
            for(const o of objects)o[1]()
            const q=sprite, n=q[4]==='Pet'||q[4]==='Shoot'?10:6
            out.push([since,tide.scene?.kind??null,s.scene?.age??null,s.eating,q[4],q[3],Math.floor(q[6]*n),pictures.filter(p=>p==='11,7'||p==='10,7').length])
          }
          console.log(JSON.stringify(out))""" % json.dumps((WEB/"dragon.js").as_uri()),
            dict(rows=rows, spot=spot))

    def test_it_sits_up_with_no_bread_left_when_something_else_begins(self):
        """Whoever reads fast is at the picture while it still eats: one gulp, the head up, then the camera."""
        for kind in ('shoot', 'write', 'sit', 'sea'):
            for wait in (3.9, 5, 6.3, 8.5, 11, 13.5, 15):
                with self.subTest(kind, wait=wait):
                    rows = self.eaten(wait, lambda f: f.tide_play(kind, [0, 1]))
                    self.assertTrue(any(r[1] == kind for r in rows))
                    late = [r for r in rows if r[0] > 1.05]
                    self.assertEqual({None}, {r[3] for r in late}, 'it does not go on eating afterwards either')
                    if kind != 'sea':
                        self.assertEqual({0}, {r[7] for r in late}, 'no loaf left')
                    if wait < 13:
                        self.assertEqual(('Pet', 6), tuple(rows[0][4:6]), 'the head is still down')
                    up = next(r for r in rows if r[4] == 'Idle')
                    self.assertLess(.2 if wait < 13.9 else -1, up[0])
                    self.assertEqual(1, up[6], 'upright, and only then does it turn')
                    self.assertIn(up[5], (6, 7))
                    if kind == 'shoot':
                        count = [r for r in rows if r[1] == 'shoot' and r[2] >= 1.1]
                        self.assertGreater(len(count), 60)
                        self.assertEqual({('Idle', 0)}, {tuple(r[4:6]) for r in count}, 'looks into the camera')
                        self.assertEqual({1, 2}, {r[6] for r in count})

    def test_it_sits_up_as_soon_as_the_words_say_so(self):
        """"It sits up straight between them" can be on screen while it still eats; the picture that follows
        does not make it gulp a second time."""
        rows = node("""
          const out=[], art={imgs:{lampIdle:1,lampPet:1},glow(){},sprite:(...a)=>out.at(-1).push(a[4],a[3])}
          const c=new Proxy({},{get:()=>()=>{},set:()=>true})
          for(let t=5;t<10;t+=.05){
            const shoot=t>8.7, tide={now:t,moment:{kind:'eat',at:0,seats:[0,1],...shoot&&{until:8.7}},...shoot&&{scene:{kind:'shoot',at:8.7,seats:[0,1]}}}
            const s=T.begin({tide,spots:[{id:'lamplight',x:22,y:37}]},t>8.5?[]:[{spot:'dragon_photo',line:t<7?2:3}],[[500,900],[560,900]],t)
            out.push([t,s.eating]);T.drawAmpharos(art,c,540,900,t,1.6,6)
          }
          console.log(JSON.stringify(out))""")
        self.assertTrue(all(r[1] is not None and r[2] == 'Pet' for r in rows if r[0] < 6.95))
        self.assertEqual({(None, 'Idle')}, {tuple(r[1:3]) for r in rows if r[0] > 8.05})
        self.assertEqual({0}, {r[3] for r in rows if r[0] > 8.1}, 'also between the last page and the scene')

    def test_the_hand_waits_until_the_mouth_is_empty(self):
        for wait in (5, 8.5, 12):
            with self.subTest(wait):
                rows = self.eaten(wait, lambda f: f.pet_dragon(0))
                gone = next(n for n, r in enumerate(rows) if r[3] is None)
                self.assertEqual(('Idle', 1), (rows[gone-1][4], rows[gone-1][6]), 'it sat up first')
                self.assertEqual({0}, {r[7] for r in rows[gone:]})
                self.assertEqual({None}, {r[3] for r in rows[gone:]})

    def test_it_greets_nobody_with_its_mouth_full(self):
        """Somebody rides past on Lapras, or comes back, while it eats: it goes on, and greets them later."""
        def ride(f):
            f.dragon_armed, f.dragon_rest = [True, True], 0
        rows = self.eaten(6, ride, 240)
        eating = [r for r in rows if r[3] is not None]
        self.assertGreater(eating[-1][0], 9, 'it eats up')
        self.assertNotIn('Shoot', {r[4] for r in eating})
        self.assertIn('Shoot', {r[4] for r in rows}, 'and then says hello')

    def test_the_rest_of_the_bread_goes_to_the_mouth_without_a_jump(self):
        paths = node("""
          const out=[]
          for(let eating=2.5;eating<13.9;eating+=.3)for(let n=0;n<3;n++){const row=[];for(let s=0;s<=.6;s+=1/60)row.push(T.gulp(eating,n,s));out.push([T.bite(eating),n,row])}
          console.log(JSON.stringify(out))""")
        for now, n, row in paths:
            self.assertEqual(sorted(row), row)
            self.assertEqual(1, row[-1])
            if n == now['n'] and not now['gone']:
                self.assertAlmostEqual(now['up'], row[0], 6)
            if n > now['n']:
                self.assertEqual(0, row[0])
            self.assertLess(max((b-a for a, b in zip(row, row[1:])), default=0), .1)

    def test_the_lowered_head_has_a_face(self):
        heads = node('''
          const H=await import(%s)
          console.log(JSON.stringify([H.HEADS,H.petSheet({imgs:{lampIdle:{bounds:{}}},sheets:{lampIdle:[24,24,4]}})]))'''
          % json.dumps((WEB/'dragon_head.js').as_uri()), [])
        self.assertFalse(heads[1], 'a stand-in keeps its own picture')
        for name, head in heads[0].items():
            with self.subTest(name):
                rows = head['rows']
                self.assertEqual(1, len({len(row) for row in [*rows, *head['open'].values()]}))
                self.assertLessEqual(head['x']+len(rows[0]), 32)
                self.assertTrue({'e', 'f'} <= set(''.join(rows)), 'the jewel')
                eyes = [''.join(rows[int(n)] for n in head['open']), ''.join(head['open'].values())]
                self.assertNotIn('d', eyes[0])
                self.assertEqual(1 if name == 'side' else 2, eyes[1].count('d'))

    def test_no_map_uses_the_lighthouse_of_long_ago(self):
        self.assertFalse([z for z, m in enumerate(MAPS) for b in m.get('buildings', ()) if b[2] == 'light'])
        for name in ('fx.js', 'life.js', 'world/props.js'):
            self.assertNotIn("kind === 'light'", (WEB/name).read_text().replace("kind==='", "kind === '"), name)


class InTheDark(unittest.TestCase):
    """Whoever comes to the town does not see it yet: nothing of its story begins before the picture."""
    TALK = """
          const talk=(id,texts)=>({ticket:7,id,dialogue:texts.map(text=>({speaker:'乔叔',text})),buttons:[]})
          const look=(change,on)=>{const s=state(change);show(on);F.update(s,0);F.resume(s,0);return s}
          const shown=()=>!el('storyDialogue').hidden"""

    def test_story_and_letter_begin_with_the_first_line(self):
        for key in ('tide_opening', 'tide_quest', 'tide_letter', 'lamplight'):
            with self.subTest(key):
                got = page(self.TALK+"""
          const come=s=>{s.scene.trip.point=talk(%s,['一','二','三'])}
          look(come,false); for(const k of ['e',' ','enter','e'])press(k)
          const dark=[shown(),F.talkInfo()]
          look(come,true); const lit=[shown(),W.opened(),F.talkInfo().stage]
          out([dark,lit,sent.filter(q=>q[0]==='resolve'||q[0]==='dismiss').length])""" % json.dumps(key), 'tide_town')
                self.assertEqual([[False, None], [True, True, 0], 0], got)

    def test_what_a_scene_sounded_like_in_the_dark_is_not_made_up_for(self):
        got = page(self.TALK+"""
          let now=performance.now(); performance.now=()=>now
          const at=t=>s=>{s.scene.trip.tide={...s.scene.trip.tide,now:50+t,moment:{kind:'coins',at:50,seats:[0,1],span:2.2}}}
          heard.length=0
          for(let t=0;t<1.2;t+=.1){now+=100;look(at(t),false)}
          const dark=heard.filter(c=>c==='coin').length
          for(let t=1.2;t<2.1;t+=.1){now+=100;look(at(t),true)}
          out([dark,heard.filter(c=>c==='coin').length])""", 'tide_town')
        self.assertEqual([0, 1], got)


if __name__ == '__main__':
    unittest.main()
