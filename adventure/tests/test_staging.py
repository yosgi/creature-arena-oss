"""A story scene with a cast: whoever is far away comes over, and one picture holds everybody (field/staging.py,
web/world/staged.js)."""
import dataclasses
import unittest
from math import dist
from unittest import mock

from field.awake import awake
from field.both import WAIT
from field.staging import fits
from stories import registry
from test_split_view import ARRANGE, node
from test_story_for_both import RESULT, Two
from world.boxes import creature, person
from world.places import SPOTS
from world.regions import OUTDOORS, TILE, TOWN, center, clear

MEADOW = next(z for z in range(OUTDOORS) if z != TOWN)
KEY = next(k for k, once in registry.ONCE.items() if once.both and k == 'tide_departure')
CAST = [person(33, 24), creature(35, 24, 60, 50)]


class Staged(Two):
    def setUp(self):
        self.start()
        self.cast = CAST
        once = dataclasses.replace(registry.ONCE[KEY], cast=lambda f, i: self.cast, first=None, still=None, near=None)
        patch = mock.patch.dict(registry.ONCE, {KEY: once})
        patch.start()
        self.addCleanup(patch.stop)
        self.f.players[0]['pos'], self.f.players[1]['pos'] = center(32, 25), center(9, 24)

    def boxes(self):
        return [self.f.hero_box(i) for i in range(2)]

    def test_the_friend_far_away_comes_over_and_all_fit_in_one_picture(self):
        f = self.f
        self.assertGreater(dist(f.players[0]['pos'], f.players[1]['pos']), 400)
        f.tide_open(0, KEY)
        self.tick(reads=())
        self.assertEqual([KEY, KEY], [f.panel[i] and f.panel[i][0] for i in range(2)])
        self.assertTrue(fits([*CAST, *self.boxes()]), f.players)
        at = f.players[1]['pos']
        self.assertTrue(clear(at, TOWN, f.walls(1, TOWN)))
        self.assertGreaterEqual(dist(at, f.players[0]['pos']), 24)
        view = f.stage_view(0)
        self.assertEqual((True, 2), (view['both'], len(view['boxes'])))
        self.assertEqual(view, f.stage_view(1))

    def test_two_pages_of_one_talk_are_one_scene(self):
        """Each opened it for themselves, at once or one after the other: the second stood where the first was not seen."""
        f = self.f
        for later in (0, .5):
            with self.subTest(later=later):
                self.again()
                f.placed_for = {}
                f.players[0]['pos'], f.players[1]['pos'] = list(center(32, 25)), list(center(9, 24))
                with mock.patch.object(type(f), 'can_listen', lambda *a: False):
                    f.open_talk(0, KEY)
                    if later:
                        self.tick(later, reads=())
                    f.open_talk(1, KEY)
                    self.tick(reads=())
                    self.assertNotEqual(f.panel[0][1], f.panel[1][1])
                    self.assertTrue(fits([*CAST, *self.boxes()]), f.players)
                    self.assertTrue(f.stage_view(0)['both'])

    def test_the_one_who_is_there_stays_whichever_seat_opens_it(self):
        f = self.f
        for near in (0, 1):
            with self.subTest(near=near):
                self.again()
                f.players[near]['pos'], f.players[1-near]['pos'] = list(center(32, 25)), list(center(9, 24))
                f.placed_for = {}
                f.tide_open(near, KEY)
                self.tick(reads=())
                self.assertEqual(list(center(32, 25)), f.players[near]['pos'])
                self.assertTrue(fits([*CAST, *self.boxes()]), f.players)

    def test_whoever_stands_near_enough_is_not_moved(self):
        f = self.f
        f.players[1]['pos'] = list(center(36, 26))
        before = [list(p['pos']) for p in f.players]
        f.tide_open(0, KEY)
        self.tick(reads=())
        self.assertEqual(before, [p['pos'] for p in f.players])

    def test_it_waits_for_the_result_page_and_then_shows_both(self):
        f = self.f
        f.results[1] = dict(RESULT)
        f.tide_open(0, KEY)
        self.tick(2, reads=())
        self.assertEqual([None, None], f.panel)
        self.assertIsNone(f.stage_view(0))
        f.results[1] = None
        self.tick(1, reads=())
        self.assertEqual([KEY, KEY], [p and p[0] for p in f.panel])
        self.assertTrue(fits([*CAST, *self.boxes()]))

    def test_nobody_is_brought_to_a_scene_that_is_over(self):
        f, self.cast = self.f, None
        before = list(f.players[1]['pos'])
        f.tide_open(0, KEY)
        self.tick(reads=())
        self.assertEqual(before, f.players[1]['pos'])
        self.assertIsNone(f.stage_view(0))

    def test_they_may_walk_away_afterwards(self):
        """Brought once for each page, not held there."""
        f = self.f
        f.tide_open(0, KEY)
        self.tick(reads=())
        f.players[1]['pos'] = list(center(9, 24))
        self.tick(.3, reads=())
        self.assertEqual(list(center(9, 24)), f.players[1]['pos'])

    def test_the_first_one_takes_as_few_steps_as_possible(self):
        """One pixel outside the picture, 1P was set down on the other shore, and "called" by a friend who was not there."""
        f = self.f
        f.results[1] = dict(RESULT)
        at = next(center(x, 25) for x in range(33, 14, -1)
                  if clear(center(x, 25), TOWN, f.walls(0, TOWN)) and not fits([*CAST, f.hero_box(0, center(x, 25))]))
        f.players[0]['pos'] = list(at)
        told = f.notices[0]
        self.assertTrue(f.bring(0, CAST))
        self.assertTrue(fits([*CAST, f.hero_box(0)]))
        self.assertLess(dist(at, f.players[0]['pos']), 3*TILE)
        self.assertIs(told, f.notices[0])

    def test_a_long_battle_is_no_absence(self):
        """Nobody has to press anything in a battle: after a minute of it the scene no longer waited for its result page."""
        f = self.f
        s = SPOTS['tide']
        for i in (0, 1):
            f.players[i].update(region=s['z'], pos=center(s['x'], s['y']+1))
        f.begin_trial(0, 'tide', True)
        f.now += 200
        f.finish(0, 'B')
        self.assertTrue(all(f.results))
        self.assertTrue(all(awake(f, i) for i in (0, 1)))

    def test_a_scene_that_runs_by_itself_waits_and_gathers(self):
        f = self.f
        f.results[1] = dict(RESULT)
        self.tick()
        self.assertEqual((), f.gather_scene('home', TOWN, CAST))
        f.results[1] = None
        self.assertEqual((0, 1), f.gather_scene('home', TOWN, CAST))
        self.assertTrue(fits([*CAST, *self.boxes()]))

    def test_it_waits_for_nobody_for_ever(self):
        f = self.f
        f.results[1] = dict(RESULT)
        self.assertEqual((), f.gather_scene('home', TOWN, CAST))
        self.tick(WAIT+1, reads=())
        self.assertEqual((0,), f.gather_scene('home', TOWN, CAST))
        f.results[1], f.offline[1] = None, True
        self.assertEqual((0,), f.gather_scene('home', TOWN, CAST))

    def test_whoever_is_on_another_map_is_neither_waited_for_nor_fetched(self):
        f = self.f
        for away in (0, 1):
            f.players[1-away].update(region=TOWN, pos=center(9, 24))
            f.players[away].update(region=MEADOW, pos=center(20, 20))
            f.results[away] = dict(RESULT)
            self.assertEqual((1-away,), f.gather_scene('home', TOWN, CAST))
            self.assertEqual((MEADOW, tuple(center(20, 20))), (f.players[away]['region'], tuple(f.players[away]['pos'])))
            f.results[away] = None


class Picture(unittest.TestCase):
    BOX = "const box=[45,180,435,266], big=[760,500,860,600], old=[690,560,718,602]\n"

    def test_one_picture_holds_the_creature_the_person_and_both_trainers(self):
        got = node(ARRANGE+self.BOX+"""
          const cast=[{box:big},{box:old}], res=[]
          for(const [p,q] of [[[700,640],[880,640]],[[640,610],[900,600]],[[880,640],[700,640]]]) for(const right of [0,1]) {
            t+=5; const o=look(p,q,{boxes:[box],oneTalk:true,right,things:[cast,cast]}), [x,y]=o.at[0]
            res.push(!o.half,...[big,old].map(b=>b[0]>=x&&b[1]>=y&&b[2]<=x+w&&b[3]<=y+180),...o.bodies.map(b=>b[0]>=0&&b[1]>=0&&b[2]<=w&&b[3]<=184)) }
          out(res)""")
        self.assertTrue(all(got), got)

    def test_alone_the_camera_moves_until_all_of_them_are_seen(self):
        got = node(ARRANGE+self.BOX+"""
          const G=await import(url+'world/staged.js'), res=[], from=[700-240,640-135], hold=(stage,n=120)=>{ let at; for(let k=0;k<n;k++){t+=1/60; at=G.hold(0,t,{stage,from,people:[[700,640]],boxes:[box],corner,w,h})} return at }
          hold(null)
          const [x,y]=hold({boxes:[big,old]})
          res.push(...[big,old].map(b=>b[0]>=x&&b[1]>=y&&b[2]<=x+w&&b[3]<=y+181), 700>x&&640<y+184)
          const back=hold(null); res.push(Math.hypot(back[0]-from[0],back[1]-from[1])<1)
          out(res)""")
        self.assertTrue(all(got), got)

    def test_a_large_partner_is_put_away_and_comes_back(self):
        got = node("""const G=await import(url+'world/staged.js'), stage={boxes:[[0,0,28,42]]}
          let now=0
          const run=(stage,body)=>{ let k; for(let n=0;n<60;n++) k=G.shown(0,stage,body,[],now+=1/60); return k }
          out([run(null,[60,0,120,60]),run(stage,[60,0,120,60]),run(null,[60,0,120,60]),run(stage,[60,0,90,30]),run(stage,[10,0,40,30])])""")
        self.assertEqual([1, 0, 1, 1, 0], got)


if __name__ == '__main__':
    unittest.main()
