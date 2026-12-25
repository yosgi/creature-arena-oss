"""Snorlax wakes up before two trainers: wherever the friend stands, it is one picture that comes once and goes once.

The real server plays each way to wake it; world.js then gives the cameras frame by frame, 60 a second. The test
takes some of the places around it, `python3 test_meadow_picture.py [way ...]` all of them (half an hour)."""
import json
import random
import sys
import tempfile
import unittest
from math import dist
from pathlib import Path

from picture import draw, game as painted
from stories.meadow_data import MEADOW
from test_meadow_story import game, wake
from world.regions import center, clear

SIZES = [[450, 253], [360, 270]]  # the world in a window of 1280x720 and of 1024x768
WAYS = ('fight', 'flute', 'bread')
COMES = 2  # seconds until the picture is there
JUMP = 7  # world pixels a camera moves in one frame at most
JS = """
const M=await import(url+'maps/windmill_meadow_story.js'), res=[], ready=new Error('the cameras are known')
// Only the cameras count: a view ends where it would begin to paint.
const paper=new Proxy({},{get:(o,k)=>k==='save'?()=>{throw ready}:none,set:()=>true})
let line=null
const pen=new Proxy({},{get:(o,k)=>k==='moveTo'?(x,y)=>{line=[x,y]}:k==='lineTo'?(x,y)=>{line=[...line.slice(0,2),x,y]}:none,set:()=>true})
for(const {way,frames:kept,friends,still} of D.plays) for(const friend of friends) for(const [w,h] of D.sizes) {
  const frames=structuredClone(kept) // new states: only those set the clock of the page
  now+=30; let from=null, before=null, was=null
  const r={way,friend:friend.map(v=>Math.floor(v/24)),size:w,frames:0,one:0,twice:0,face:0,later:0,out:0,jump:0,switches:0,far:1}
  for(let n=0;n+1<frames.length;n++) for(let q=0;q<6;q++) {
    const [mead,p]=frames[n], next=frames[n+1][1]
    const at=[0,1].map(i=>i&&still?friend:p[i].map((v,k)=>v+(next[i][k]-v)*q/6))
    now+=1/60
    const seats=[0,1].map(me=>{ const v=D.view[me]; return {me,s:{...v,scene:{...v.scene,trip:{...v.scene.trip,mead}},players:v.players.map((x,i)=>({...x,pos:at[i]}))}} })
    W.frame(now,seats)
    const cam={split:true,pts:at,tags:['1P','2P'],focus:[null,null]}, far=W.farther(seats.map(v=>({...v,cam})),w,h,now), W2=Math.ceil(w*far), H2=Math.ceil(h*far)
    for(const {s,me} of seats) try { W.drawView(paper,s,me,W2,H2,now,{...cam,clip:me===1,defer:true}) } catch(e) { if(e!==ready) throw e }
    const awake=!!(mead.move||mead.walk)
    if(!awake&&from===null) continue
    from??=now
    const views=[0,1].map(i=>W.viewOf(i)), [a,b]=views, gap=Math.hypot(a.x-b.x,a.y-b.y), two=gap>3, {box,face:[u,v]}=M.where(mead,now)
    line=null; W.seamOver(pen,W2,H2)
    const side=(i,x,y)=>line?Math.sign((x-views[i].x-line[0])*(line[3]-line[1])-(y-views[i].y-line[1])*(line[2]-line[0])):0, own=[0,1].map(i=>side(i,...at[i]))
    const sees=(i,x,y)=>x>=views[i].x&&y>=views[i].y&&x<=views[i].x+views[i].w&&y<=views[i].y+views[i].h&&(!two||side(i,x,y)===own[i])
    r.frames++; r.one+=!two; r.far=Math.max(r.far,far)
    // The line between the halves shows from about ten pixels on.
    const parted=gap>(was?1:10)
    if(was!==null&&was!==parted) r.switches++
    was=parted
    let both=0
    if(two) for(let i=1;i<8;i++) for(let j=1;j<8;j++) { const x=box[0]+(box[2]-box[0])*i/8, y=box[1]+(box[3]-box[1])*j/8; both+=sees(0,x,y)&&sees(1,x,y) }
    r.twice+=both>2
    // Once the one picture has gone everybody has their own again, and Snorlax is walking off.
    const lost=![0,1].some(i=>[[-22,-24],[22,-24],[-22,16],[22,16]].every(([x,y])=>sees(i,u+x,v+y)))
    if(mead.move&&now-from>D.comes) r[r.one&&parted?'later':'face']+=lost
    r.out+=[0,1].some(i=>!sees(i,at[i][0],at[i][1]-34)||!sees(i,...at[i]))
    const middle=views.map(c=>[c.x+c.w/2,c.y+c.h/2])
    // The last look at it: asleep, and what they say about it lies over the lower part of the picture.
    if(!awake&&!parted) r.last=[0,1].some(i=>[[-22,-24],[22,16]].every(([x,y])=>sees(i,u+x,v+y))&&v+16<views[i].y+views[i].h*.67)
    if(before) r.jump=Math.max(r.jump,...middle.map((m,i)=>Math.hypot(m[0]-before[i][0],m[1]-before[i][1])))
    before=middle
  }
  res.push(r)
}
fs.writeFileSync(D.to,JSON.stringify(res)); out(0)"""


def play(way, friend, seed=None):
    """What the page gets, ten times a second: Snorlax and where the two stand. seed: both walk about."""
    f, frames, chance, sticks = game(), [], random.Random(seed), [[0, 0], [0, 0]]
    f.flags['meadow_met'] = '1'
    f.players[0]['pos'], f.players[1]['pos'] = center(52, 23), center(*friend)

    def tick():
        if seed is not None and len(frames) > 8:
            for i in (0, 1):
                if chance.random() < .07:
                    sticks[i] = chance.choice([[1, 0], [-1, 0], [0, 1], [0, -1], [0, 0], [-.7, .7], [.7, -.7]])
                f.act(i, 'axis', list(sticks[i]))
        f.tick(.1)
        f.unseen, f.panel = [0, 0], [None, None]
        frames.append(json.loads(json.dumps([f.view(0)['trip']['mead'], [list(p['pos']) for p in f.players]])))
    for _ in range(3):
        tick()
    wake(f, way)
    after = 0
    for n in range(330):
        tick()
        if any(p['region'] != MEADOW for p in f.players):
            return frames[:-1]
        if n % 8 == 0 and f.road_move and f.road_move['phase'] == 'hands':
            f.road_hand(0)
        after += f.road_move is None and not frames[-1][0].get('walk')
        if after > 20:
            break
    return frames


def cells():
    """Where a friend can stand: near enough to be moved along by the scene, and further away."""
    walls = game().walls(0, MEADOW)
    free = [(x, y) for x in range(36, 64) for y in range(9, 42) if clear(center(x, y), MEADOW, walls)]
    near = [c for c in free if dist(center(*c), center(53, 24)) < 172]
    return near, [c for c in free if c not in near]


def sweep(ways, near, away, walks=()):
    """near: they step aside for Snorlax; away: they stand still; walks: (cell, seed), both run about."""
    plays = []
    for way in ways:
        plays.append(dict(way=way, frames=play(way, (40, 34)), friends=[center(*c) for c in away], still=True))
        plays += [dict(way=way, frames=play(way, c), friends=[center(*c)], still=False) for c in near]
        plays += [dict(way=way, frames=play(way, c, n), friends=[center(*c)], still=False, seed=n) for c, n in walks]
    g, got = painted('windmill_meadow', ((50, 24), (52, 24))), []
    g.field.flags['meadow_met'] = '1'
    g.field.tide_story['active'] = True
    with tempfile.TemporaryDirectory() as tmp:
        to = Path(tmp)/'got.json'
        for p in plays:
            for k in range(0, len(p['friends']), 40):
                draw(g, JS, lambda d: d.update(plays=[{**p, 'friends': p['friends'][k:k+40]}], sizes=SIZES, comes=COMES, to=str(to)))
                got += json.loads(to.read_text())
    return got


def bad(r):
    """What is wrong with the picture of one friend. too far: even the widest picture does not hold them."""
    out = [k for k in ('twice', 'out') if r[k]]
    # In two halves it may get out of sight walking off, for less than a second.
    if r['face'] > (0 if r['one'] else 45):
        out.append('face')
    return out+['jump']*(r['jump'] > JUMP)+['switches']*(r['switches'] > 2)


class Picture(unittest.TestCase):
    def check(self, got):
        wrong = [(bad(r), r) for r in got if bad(r)]
        self.assertEqual([], wrong, wrong)
        near = [r for r in got if dist(r['friend'], (53, 24)) < 7]
        self.assertTrue(near and all(r['one'] for r in near), near)

    def test_one_picture_comes_once_and_goes_once(self):
        near, away = cells()
        got = sweep(('fight',), near[::34], away[::60])+sweep(('flute',), near[17::45], away[30::90])
        self.assertGreater(len(got), 30)
        self.check(got)

    def test_the_last_look_is_its_sleeping_face(self):
        got = sweep(('flute', 'fight'), [(53, 25), (50, 25), (55, 22)], ())
        self.check(got)
        self.assertEqual([True]*len(got), [r['last'] for r in got], got)

    def test_whoever_walks_stays_in_their_picture(self):
        self.check(sweep(('flute', 'bread'), (), (), [((46, 30), 5), ((50, 29), 2), ((47, 21), 4)]))


if __name__ == '__main__':
    near, away = cells()
    result = sweep(sys.argv[1:] or WAYS, near, away, [(c, n) for n, c in enumerate((near+away)[::9])])
    print(len(result), 'plays;', sum(not r['one'] for r in result), 'with a friend too far away;', 'furthest', max(r['far'] for r in result),
          'jump', round(max(r['jump'] for r in result), 1), 'worst face', max(r['face'] for r in result), 'after it', max(r['later'] for r in result))
    for r in result:
        if bad(r):
            print(bad(r), r)
    for r in result:
        if not r['one']:
            print('two halves', r)
