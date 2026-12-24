"""Whoever arrives somewhere never sees a place without its ground and houses (web/world/arrival.js):
not on opening the page, by a door, by a flight, nor while two trainers are on two maps, and on a
slow computer they wait in the dark only for a limited time."""
import json
import subprocess
import unittest

from picture import WEB, draw, game
from transport.static_data import DATA
from world.regions import GATES, Z, center

# A painter that finishes `speed` jobs per frame, and what each seat saw in every frame.
SLOW = """
  let speed=1
  const jobs=[], asked=[]
  globalThis.Worker=class{constructor(){globalThis.painter=this} terminate(){} postMessage(m){jobs.push(m);asked.push(m)}}
  globalThis.fetch=async url=>({ok:true,json:async()=>JSON.parse(JSON.stringify(D.maps[/region-(\\d+)/.exec(url)[1]]))})
  const px=n=>({data:new Uint8ClampedArray(n*n*4),w:n,h:n})
  const work=()=>{for(let left=speed;left>0&&jobs.length;left--){const m=jobs.shift()
    painter.onmessage({data:m.prop?{prop:m.prop+':'+m.v,...px(9),ax:4,ay:8}:m.foam?{id:m.id,foam:px(9),shimmer:px(9),at:new Map()}:{id:m.id,x:m.x,y:m.y,...px(192)}})}}
  const {regions,loadArea}=await import(url+'world/regions.js')
  const bare=(z,me)=>{const R=regions.get(z),v=W.viewOf(me);let n=0
    if(R.indoor)return 0
    for(let j=Math.floor(v.y/192);j<Math.min(R.height,v.y+v.h)/192;j++)for(let i=Math.floor(v.x/192);i<Math.min(R.width,v.x+v.w)/192;i++)if(!R.chunks.has(i+','+j))n++
    return n}
  // Frames of both seats. where: [[region, [x, y]], ...]. Gives per seat: frames in the dark before
  // it opened, and frames it saw with ground missing.
  const play=async(where,frames)=>{
    const seen=[0,1].map(()=>({dark:0,bare:0}))
    for(let n=0;n<frames;n++){
      const states=[0,1].map(me=>({me,s:{...D.view[me],players:D.view[me].players.map((p,i)=>({...p,region:where[i][0],pos:where[i][1]}))}}))
      now+=1/60; W.frame(now,states)
      for(const {s,me} of states){
        W.drawView(canvas(),s,me,450,270,now,{split:true,clip:me===1,defer:true,pts:where.map(q=>q[1]),tags:['1P','2P'],focus:[null,null]})
        if(W.openTo(me))seen[me].bare+=bare(where[me][0],me)>0; else seen[me].dark++
      }
      work()
      if(n%4===0)await new Promise(d=>setTimeout(d,n%40?0:45))
    }
    return seen
  }
  const go=async(z,seats=[0,1])=>{const data=await loadArea(z);for(const i of seats)W.enterRegion(z,data,i)}
"""


def maps(data):
    data['maps'] = {z: DATA['region-%d.json' % z] for z in map(Z, ('starfall_lake', 'ranch', 'tide_town', 'windmill_meadow', 'room.bakery'))}


def play(body, zone='starfall_lake', at=((20, 20), (21, 20))):
    return draw(game(zone, at), SLOW+body, maps)


def spot(x, y):
    return json.dumps(list(center(x, y)))


class Ground(unittest.TestCase):
    def test_opening_the_page_shows_nothing_before_its_ground(self):
        a, b = play('out(await play([[D.z,%s],[D.z,%s]],400))' % (spot(20, 20), spot(21, 20)))
        self.assertEqual([0, 0], [a['bare'], b['bare']])
        self.assertGreater(a['dark'], 5)
        self.assertLess(a['dark'], 240)
        # One picture: both halves brighten together.
        self.assertLessEqual(abs(a['dark']-b['dark']), 1)

    def test_out_of_a_room_the_ground_is_ready_before_the_door_opens(self):
        room, town = Z('room.bakery'), Z('tide_town')
        landing = next(g['landing'] for g in GATES[room] if g['to'] == town)
        got = play("""
          await play([[D.z,[190,190]],[D.z,[214,190]]],600)
          speed=0 // nothing more is painted once they are outside
          await go(%d); out(await play([[%d,%s],[%d,%s]],60))""" % (town, town, spot(*landing), town, spot(*landing)),
            'room.bakery', ((8, 8), (9, 8)))
        for seat in got:
            self.assertEqual(0, seat['bare'])
            # A moment for the small tiles the page itself still puts together.
            self.assertLessEqual(seat['dark'], 3)

    def test_two_maps_at_once_wait_each_for_their_own_ground(self):
        a, b = Z('ranch'), Z('windmill_meadow')
        got = play("""
          await play([[D.z,%s],[D.z,%s]],300)
          await go(%d,[0]); await go(%d,[1]); out(await play([[%d,%s],[%d,%s]],500))""" % (
            spot(20, 20), spot(21, 20), a, b, a, spot(26, 34), b, spot(28, 24)))
        for seat in got:
            self.assertEqual(0, seat['bare'])
            self.assertGreater(seat['dark'], 5)

    def test_one_who_stays_is_not_put_in_the_dark_by_the_other(self):
        got = play("""
          await play([[D.z,%s],[D.z,%s]],400)
          await go(%d,[0]); out(await play([[%d,%s],[D.z,%s]],300))""" % (
            spot(20, 20), spot(21, 20), Z('ranch'), Z('ranch'), spot(26, 34), spot(21, 20)))
        self.assertEqual([0, 0, 0], [got[0]['bare'], got[1]['bare'], got[1]['dark']])

    def test_a_flight_within_a_map_waits_as_well(self):
        got = play("""
          speed=2; await play([[D.z,%s],[D.z,%s]],60)
          speed=1; out(await play([[D.z,%s],[D.z,%s]],400))""" % (spot(12, 12), spot(13, 12), spot(52, 36), spot(53, 36)))
        self.assertEqual([0, 0], [seat['bare'] for seat in got])

    def test_a_gym_opens_when_its_room_is_lit(self):
        for zone in ('room.wind_gym', 'room.tide_gym'):
            got = play("""
              const X=await import(url+'rooms/rooms.js'), id=%s, rows=[]
              for(let n=0;n<900;n++){
                now+=1/60; W.frame(now,[0,1].map(me=>({me,s:D.view[me]})))
                const lit=X.painted(id,regions.get(D.z).map)
                for(const me of [0,1]) W.drawView(canvas(),D.view[me],me,450,270,now,{split:true,clip:me===1,defer:true,tags:['1P','2P'],focus:[null,null]})
                rows.push([lit,W.openTo(0),W.openTo(1)])
                if(lit && rows.length>5 && rows.at(-5)[0]) break
              }
              const from=rows.findIndex(q=>q[0])
              out([from>0, rows.slice(0,from).some(q=>q[1]||q[2]), rows.at(-1)])""" % json.dumps(zone), zone, ((12, 19), (14, 19)))
            self.assertEqual([True, False, [True, True, True]], got)

    def test_nobody_waits_longer_than_the_limit(self):
        # A painter that never answers: the rough ground of the map after four seconds.
        got = play('speed=0; out(await play([[D.z,%s],[D.z,%s]],280))' % (spot(20, 20), spot(21, 20)))
        for seat in got:
            self.assertTrue(235 <= seat['dark'] <= 245, seat)
            self.assertGreater(seat['bare'], 20)


class Curtain(unittest.TestCase):
    def ask(self, body):
        js = "const A=await import(%s);%s" % (json.dumps((WEB/'world/arrival.js').as_uri()), body)
        got = subprocess.run(['node', '--input-type=module', '-e', js], capture_output=True, text=True, timeout=30)
        self.assertEqual('', got.stderr)
        return json.loads(got.stdout)

    def test_the_fade_starts_when_nothing_is_missing(self):
        got = self.ask("""const at=(t,lack)=>A.curtain(0,'a',10,0,lack,t)
          console.log(JSON.stringify([at(10,true),A.opened(0),at(11,true),at(11.1,false),A.opened(0),at(11.26,false),at(12,false),at(13,true)]))""")
        self.assertEqual([1, False, 1, 1, True], got[:5])
        self.assertAlmostEqual(.5, got[5], 2)
        # Running faster than the painter afterwards does not turn the picture dark.
        self.assertEqual([0, 0], got[6:])

    def test_two_who_are_moved_together_see_the_same_dark(self):
        for first in (0, 1):  # which half lacks something
            got = self.ask("""const both=(t,jump,lack)=>[0,1].map(i=>A.curtain(i,'a',10,jump,lack===i,t))
              both(10,0,-1); both(12,0,-1); both(13,13,%d)
              console.log(JSON.stringify([both(13.02,13,-1),both(13.18,13,-1),both(14,13,-1),both(14.1,13,0)]))""" % first)
            self.assertEqual([[1, 1], [.5, .5], [0, 0], [0, 0]], [[round(v, 2) for v in q] for q in got])

    def test_a_place_that_is_ready_fades_in_as_from_the_arrival(self):
        self.assertEqual([.5, 0], [round(v, 2) for v in self.ask(
            "console.log(JSON.stringify([10.16,11].map(t=>A.curtain(0,'a',10,0,false,t))))")])


if __name__ == '__main__':
    unittest.main()
