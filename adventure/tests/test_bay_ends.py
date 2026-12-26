"""Tick by tick through the story of Shipwreck Bay: the tick in which something ends already shows what comes next.
One tick with the old houses, or with neither a scene nor a page, is a flash on the screen."""
import test_bay_folk
from stories.bay_data import (ASK, BAY, DOWN, FAREWELL, GYARADOS, HOLD, HOME, HOMECOMING, INTRO, PARTING, RAINED,
                              SENT, SITES)
from test_bay_story import BayStoryTest
from world.regions import TOWN


class EndsTest(BayStoryTest):
    stage = test_bay_folk.FolkTest.stage

    def step(self):
        """One tick, and what the screens get after it: scene, houses, phase, step of the farewell."""
        f = self.f
        f.tick(.05)
        view = f.bay_view(0, BAY)['bay']
        return f.bay_scene and f.bay_scene['kind'], view['houses'], view['phase'], view['step']

    def pages(self):
        return {self.f.panel[i] and self.f.panel[i][0] for i in self.f.bay_seats()}

    def ends(self, kind, page):
        """The scene that goes on now runs to its end; in that tick this page is open for everybody."""
        f = self.f
        self.assertEqual(kind, f.bay_scene and f.bay_scene['kind'])
        while f.bay_scene:
            last = self.step()
        self.assertEqual({page}, self.pages(), kind)
        if last[2] in ('rain', 'calm'):
            self.assertEqual(list(f.bay_target()), last[1], kind)
        for _ in range(10):
            self.assertEqual(last, self.step(), kind)
        self.assertEqual({page}, self.pages(), kind)

    def close(self, kind):
        """Everybody closes the page: with the next tick the scene after it runs."""
        for i in self.f.bay_seats():
            self.f.act(i, 'dismiss', None)
        self.assertEqual(kind, self.step()[0])

    def go(self, z, x, y):
        for i in (0, 1):
            self.put(i, x+i, y, z=z)

    def test_the_whole_story(self):
        for solo in (False, True):
            with self.subTest(solo=solo):
                self.room.path.unlink(missing_ok=True)
                self.start(solo)
                f = self.f
                self.go(BAY, 41, 31)
                self.assertEqual('intro', self.step()[0])
                self.ends('intro', INTRO)
                self.close('guard')
                self.ends('guard', ASK)
                self.close(None)
                f.flags.update(dict.fromkeys(SITES, 'x'))
                self.go(BAY, 47, 36)
                self.run_for(.2)
                self.beat(0, GYARADOS)
                for i in f.bay_seats():
                    if f.results[i]:
                        f.close_result(i)
                won = self.step()
                for page, scene in ((DOWN, 'rain'), (RAINED, 'plank'), (PARTING, 'part')):
                    self.assertEqual({page}, self.pages())
                    self.close(scene)
                    self.ends(scene, {DOWN: RAINED, RAINED: PARTING, PARTING: FAREWELL}[page])
                self.assertEqual('rain', won[2])
                self.choose(0, 'later')
                calm = self.step()
                self.assertEqual((None, 'calm', {None}), (calm[0], calm[2], self.pages()))
                self.assertEqual(calm, self.step())
                self.go(BAY, 33, 28)
                self.assertEqual('sendoff', self.step()[0])
                self.ends('sendoff', None)
                self.go(TOWN, 32, 30)
                f.tick(.05)
                self.go(BAY, 46, 30)
                back = self.step()  # the roofs were mended while they were away
                self.assertEqual(('home', {'fixed'}), (back[0], set(back[1])))
                self.ends('home', HOMECOMING)

    def test_after_a_night_under_a_roof_of_the_bay(self):
        f = self.stage(0, 20)
        f.flags.pop(HOME, None)
        f.flags[SENT] = 'x'
        self.go(BAY, 46, 30)
        f.tick(.05)
        self.go(HOLD, 5, 6)
        f.tick(.05)
        f.life.offset += test_bay_folk.life_hour()*12
        f.tick(.05)
        self.go(BAY, 46, 30)
        morning = self.step()
        self.assertEqual(('home', list(f.bay_target())), morning[:2])
        self.ends('home', HOMECOMING)
