"""Snorlax wakes up before two trainers: wherever the friend stands, it is one picture that comes once and goes once,
and whoever is in it stands and watches until it is over. A friend further away walks about in the usual two halves;
whoever comes so near that these are one picture stays and watches as well.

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
from stories.meadow_data import ASIDE, BACK, CROWD, FRONT, MEADOW, MEETS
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
for(const {way,frames:kept,friends,still,seed} of D.plays) for(const friend of friends) for(const [w,h] of D.sizes) {
  const frames=structuredClone(kept) // new states: only those set the clock of the page
  now+=30; let from=null, before=null, stood=null, was=null, watching=false
  const r={way,seed,friend:friend.map(v=>Math.floor(v/24)),size:w,frames:0,one:0,twice:0,face:0,out:0,jump:0,switches:0,far:1,empty:0}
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
    if(mead.crowd) r.both??=mead.crowd.length===2 // from the beginning
    const views=[0,1].map(i=>W.viewOf(i)), [a,b]=views, gap=Math.hypot(a.x-b.x,a.y-b.y), two=gap>3, {box,face:[u,v]}=M.where(mead,now)
    line=null; W.seamOver(pen,W2,H2)
    const side=(i,x,y)=>line?Math.sign((x-views[i].x-line[0])*(line[3]-line[1])-(y-views[i].y-line[1])*(line[2]-line[0])):0, own=[0,1].map(i=>side(i,...at[i]))
    const sees=(i,x,y)=>x>=views[i].x&&y>=views[i].y&&x<=views[i].x+views[i].w&&y<=views[i].y+views[i].h&&(!two||side(i,x,y)===own[i])
    r.frames++; r.one+=!two; r.far=Math.max(r.far,far)
    // The line between the halves shows faintly from about twenty pixels on.
    const pair=mead.crowd?.length===2, parted=gap>(was||pair&&!watching?1:20)
    watching=pair
    // From the moment that both watch the halves meet once and stay together. Before and after it they part and meet as always.
    if(pair&&was!==null&&was!==parted) r.switches++
    was=parted
    let both=0
    if(two) for(let i=1;i<8;i++) for(let j=1;j<8;j++) { const x=box[0]+(box[2]-box[0])*i/8, y=box[1]+(box[3]-box[1])*j/8; both+=sees(0,x,y)&&sees(1,x,y) }
    r.twice+=both>2
    const lost=![0,1].some(i=>[[-22,-24],[22,-24],[-22,16],[22,16]].every(([x,y])=>sees(i,u+x,v+y)))
    if(mead.move&&now-from>D.comes) r.face+=lost
    // Once the road is open nobody has to stand without having it before them. Until then,
    // or while a friend who joined at the last moment is led to the others, their half may still be on its way.
    const shows=i=>{ let k=0; for(let a=1;a<8;a++) for(let b=1;b<8;b++) k+=sees(i,box[0]+(box[2]-box[0])*a/8,box[1]+(box[3]-box[1])*b/8); return k>4 }
    r.empty+=[0,1].some(i=>!mead.move&&mead.stands[i]&&!shows(i))
    r.out+=[0,1].some(i=>!sees(i,at[i][0],at[i][1]-30)||!sees(i,at[i][0],at[i][1]-2))
    const middle=views.map(c=>[c.x+c.w/2,c.y+c.h/2])
    // The last look at it: asleep, and what they say about it lies over the lower part of the picture.
    if(!awake&&mead.crowd) r.last=[0,1].some(i=>[[-22,-24],[22,16]].every(([x,y])=>sees(i,u+x,v+y))&&v+16<views[i].y+views[i].h*.67)
    // Whoever stood where it lies down is put aside, and their picture with them.
    if(before&&[0,1].every(i=>Math.hypot(at[i][0]-stood[i][0],at[i][1]-stood[i][1])<5)) r.jump=Math.max(r.jump,...middle.map((m,i)=>Math.hypot(m[0]-before[i][0],m[1]-before[i][1])))
    before=middle; stood=at
  }
  res.push(r)
}
fs.writeFileSync(D.to,JSON.stringify(res)); out(0)"""


def play(way, friend, seed=None):
    """What the page gets, ten times a second: Snorlax and where the two stand. seed: both push their sticks about."""
    f, frames, chance, sticks = game(), [], random.Random(seed), [[0, 0], [0, 0]]
    read = [0]
    f.flags['meadow_met'] = '1'
    f.players[0]['pos'], f.players[1]['pos'] = center(52, 23), center(*friend)

    def tick():
        if seed is not None and len(frames) > 8:
            for i in (0, 1):
                if chance.random() < .07:
                    sticks[i] = chance.choice([[1, 0], [-1, 0], [0, 1], [0, -1], [0, 0], [-.7, .7], [.7, -.7]])
                f.act(i, 'axis', list(sticks[i]))
        f.tick(.1)
        f.unseen = [0, 0]
        read[0] = read[0]+1 if any(f.panel) else 0
        if read[0] > 25 or not f.mead_crowd:  # two and a half seconds for what is said at the end
            f.panel = [None, None]
        if any(p['region'] != MEADOW for p in f.players):
            return False
        mead = dict(f.view(0)['trip']['mead'], stands=[f.crowd_watches() and f.in_crowd(i) and not f.mead_go[i] for i in (0, 1)])
        frames.append(json.loads(json.dumps([mead, [list(p['pos']) for p in f.players]])))
    for _ in range(3):
        tick()
    wake(f, way)
    after = 0
    for n in range(330):
        if tick() is False:  # somebody ran on to the next map
            break
        if n % 8 == 0 and f.road_move and f.road_move['phase'] == 'hands':
            f.road_hand(0)
        after += f.road_move is None and not f.mead_crowd and not frames[-1][0].get('walk')
        if after > 20:
            break
    return frames


ALONE = """
const M=await import(url+'maps/windmill_meadow_story.js'), res=[]; let who=1000
for(const {way,frames} of D.plays) for(const [w,h] of D.sizes) {
  M.noPicture(); who+=100
  const r={way,size:[w,h],stands:0,after:0,empty:0}
  for(const [mead,[at]] of frames) for(let q=0;q<6;q++) {
    const t=mead.at+q/60, [x,y]=M.camera({mead},who,at[0],at[1]-20,w,h,t,[at]), {box}=M.where(mead,t)
    if(!mead.stands) continue
    let k=0
    for(let a=1;a<8;a++) for(let b=1;b<8;b++) k+=Math.abs(box[0]+(box[2]-box[0])*a/8-x)<w/2&&Math.abs(box[1]+(box[3]-box[1])*b/8-y)<h/2
    r.stands++; r.after+=!mead.move; r.empty+=k<5
  }
  res.push(r)
}
fs.writeFileSync(D.to,JSON.stringify(res)); out(0)"""


def alone(way):
    """The same for one who plays alone, until the page about it."""
    f, frames = game(True), []
    f.flags['meadow_met'] = '1'
    f.players[0]['pos'] = center(52, 23)
    wake(f, way)
    while not f.panel[0] and len(frames) < 400:
        f.tick(.1)
        f.unseen = [0, 0]
        mead = dict(f.view(0)['trip']['mead'], stands=f.crowd_watches(), at=f.now)
        frames.append(json.loads(json.dumps([mead, [list(f.players[0]['pos'])]])))
    return frames


def cells():
    """Where a friend can stand: near enough to belong to the scene, now or once the other one has stepped aside
    for Snorlax; and further away, where nothing depends on them."""
    walls = game().walls(0, MEADOW)
    free = [(x, y) for x in range(36, 64) for y in range(9, 42) if clear(center(x, y), MEADOW, walls)]
    places = [center(*c) for c in ((52, 23), *FRONT, *BACK, *ASIDE['fight'])]
    near = [c for c in free if dist(center(*c), center(53, 24)) < CROWD
            or any(all(abs(u-v) < far+24 for u, v, far in zip(center(*c), q, MEETS)) for q in places)]
    return near, [c for c in free if c not in near]


def sweep(ways, near, away, walks=()):
    """near: they belong to it; away: they stand still; walks: (cell, seed), both try to run about."""
    plays = []
    for way in ways:
        plays.append(dict(way=way, frames=play(way, (28, 24)), friends=[center(*c) for c in away], still=True))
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
    """What is wrong with the picture of one friend."""
    out = ['out'] if r['out'] else []
    # Whoever is there from the beginning always sees it. With a friend far away or just coming it may be out of
    # sight for less than a second altogether, on its way from one half to the other or while these come together.
    if r['face'] > (0 if r['both'] else 60):
        out.append('face')
    if r['empty']:
        out.append('empty')
    if r['twice']:
        out.append('twice')
    return out+['jump']*(r['jump'] > JUMP)+['switches']*(r['switches'] > 1)


class Picture(unittest.TestCase):
    def check(self, got):
        wrong = [(bad(r), r) for r in got if bad(r)]
        self.assertEqual([], wrong, wrong)
        self.assertTrue(all(r['both'] for r in got if dist(r['friend'], (53, 24)) < CROWD/24), got)

    def test_one_picture_comes_once_and_goes_once(self):
        near, away = cells()
        got = sweep(('fight',), near[::34], away[::60])+sweep(('flute',), near[17::45], away[30::90])
        self.assertGreater(len(got), 30)
        self.check(got)

    def test_the_last_look_is_its_sleeping_face(self):
        got = sweep(('flute', 'fight'), [(53, 25), (50, 25), (55, 22)], ())
        self.check(got)
        self.assertEqual([True]*len(got), [r['last'] for r in got], got)

    def test_nobody_alone_stands_before_an_empty_meadow(self):
        g = painted('windmill_meadow', ((50, 24), (52, 24)))
        g.field.flags['meadow_met'] = '1'
        g.field.tide_story['active'] = True
        with tempfile.TemporaryDirectory() as tmp:
            to = Path(tmp)/'got.json'
            draw(g, ALONE, lambda d: d.update(plays=[dict(way=w, frames=alone(w)) for w in WAYS], to=str(to),
                                              sizes=[[450, 253], [640, 360], [253, 450]]))
            got = json.loads(to.read_text())
        self.assertEqual([0]*9, [r['empty'] for r in got], got)
        self.assertTrue(all(r['stands'] > 200 for r in got), got)
        self.assertEqual({'fight'}, {r['way'] for r in got if r['after']}, got)  # it lies down right there

    def test_whoever_walks_stays_in_their_picture(self):
        self.check(sweep(('flute', 'bread'), (), (), [((47, 28), 5), ((50, 29), 2), ((47, 21), 4), ((53, 40), 61)])
                   + sweep(('fight',), (), (), [((57, 11), 64), ((56, 10), 63)]))


if __name__ == '__main__':
    near, away = cells()
    result = sweep(sys.argv[1:] or WAYS, near, away, [(c, n) for n, c in enumerate((near+away)[::9])])
    print(len(result), 'plays;', sum(not r['one'] for r in result), 'with a friend too far away;', 'furthest', max(r['far'] for r in result),
          'jump', round(max(r['jump'] for r in result), 1), 'worst face', max(r['face'] for r in result))
    for r in result:
        if bad(r):
            print(bad(r), r)
    for r in result:
        if not r['one']:
            print('two halves', r)
