"""The story of a map goes on while somebody still has a page open, and "go now" leads through it to its end
(story_course.py). One row of COURSES for each map; before a merge run it with PRESSES=full."""
import unittest

import test_maple_presses as maple
import test_mist_pines_presses as pines
import test_north_presses as north
import test_north_story as mountain
import test_red_rock_valley_presses as valley
from presses import FULL, equip
from stories import maple_story as ms, maple_town as mt, north_data as nd, school as sc, valley_words as vw
from stories.north_data import MUBO
from story_course import WALKS, Course, comes, go_now, keep_open, still_closed
from world.north_map import BRIDGE
from world.regions import TILE, center, sign_landing


def in_valley(step):
    def make(solo):
        f = valley.field({'new': 'live', 'farewell': 'guard', 'kept': 'ruin'}.get(step, step), solo)
        today = str(f.life.day(f.now))
        if step == 'new':
            for key in valley.STAGES['live']:
                f.flags.pop(key)
            f.init_valley()
            for seen in f.seen:
                seen.pop(vw.ENTER, None)
        elif step == 'farewell':
            f.flags.update({vw.FOX: vw.STOP, vw.FADE: 'wait', vw.DAY: today})
        elif step == 'kept':
            f.flags.update({vw.FOX: vw.LEAVE, vw.DAY: today})
            f.flags.pop(vw.FADE, None)
            f.init_valley()
        f.grace = [f.now, f.now]
        return f
    return make


def in_school(step, z):
    first, second, _ = sc.FOUND
    flags = {
        'quiet': {}, 'hide0': {sc.START: '1', sc.WHERE: '2:1', sc.HAUNT: '0'}, 'hide1': {sc.START: '1', first: '0'},
        'hide2': {sc.START: '1', first: '0', second: '1', sc.HAUNT: '1'}, 'last': pines.FOUND_ALL,
        'play': {**pines.FOUND_ALL, sc.PLAYED: 'A'},
        'choice': {**pines.FOUND_ALL, sc.PLAYED: 'B', sc.COUNTED: '1', sc.DONE: sc.NOTE},
        'together': pines.STATES['together'], 'stay': pines.STATES['stay']}[step]

    def make(solo):
        f = pines.game(solo)
        f.flags.update(flags)
        f.panel = [None, None]
        x, y = sign_landing(z) if z == sc.FOREST else (30, 8)
        for i in (0, 1):
            f.players[i].update(region=z, pos=center(x+i, y))
        return f
    return make


def on_mountain(step):
    def make(solo):
        f = mountain.make(solo)
        if step == 'new':
            f.flags.pop('north_met')
            for seen in f.seen:
                seen.pop(nd.MEET)
        elif step != 'gather':
            mountain.finish_gather(f)
            f.flags[nd.STEP] = step
            if nd.ORDER.index(step) >= nd.ORDER.index('nail'):
                f.flags['north_nest'] = 1
            if nd.ORDER.index(step) >= nd.ORDER.index('soup'):
                f.flags[nd.MACHAMP] = 'x'
            if step == 'done':
                f.flags.update(north.DONE)
        f.north_reset()
        return f
    return make


def in_town(step, z):
    def make(solo):
        f = maple.game(solo)
        for i in (0, 1):
            for key in maple.READ[step]:
                f.note_read(i, key)
            if step == 'after':
                f.seen[i]['maple'] = '胜利'
                f.town_set('maple_tour', i)
            f.players[i].update(region=z, pos=center(30+i, 22) if z == mt.TOWN else center(8+i, 8))
        f.panel, f.words = [None, None], [[], []]
        return f
    return make


def mountain_hands(f, i, played, luck):
    """What is gathered in games comes by itself after a while; the bridge is built with the button."""
    if f.players[i]['region'] != nd.WIND:
        return False
    step = f.north_step()
    if step == 'gather' and played > 150:
        f.flags.update(dict.fromkeys(nd.MATERIALS, 'x'), **{nd.HOME: '012'})
    if step not in ('rope', 'beam', 'nail', 'walk') or luck.random() > .75:
        return False
    if step == 'rope' and f.n_rope['mode'] in ('fly', 'catch') and (i or f.solo):
        f.players[i]['pos'] = list(f.north_landing())
    f.act(i, 'site', nd.ACT)
    return True


def school_hands(f, i, played, luck):
    """Who hides is looked for: whatever stands in the room is looked at."""
    z = f.players[i]['region']
    if f.school_stage() == 'hide1' and z == sc.SCHOOL and luck.random() < .5:
        f.stop(i)
        f.players[i]['pos'] = [sc.FRAME_X[f.school_where()[1]]+(40 if i else -40), 9*TILE-4]
        return True
    places = [s['id'] for s in f.spots_for(i, z)]
    if not places or luck.random() < .5:
        return False
    f.act(i, 'site', luck.choice(places))
    return True


def town_hands(f, i, played, luck):
    """The machines of the gym have tests of their own. After a defeat "go now" leads to the grass, on purpose:
    here they come back trained."""
    room, goal = f.gym_rooms.get(ms.GYM), f.goal(i)
    if goal and goal['id'] == 'maple' and goal['z'] == mt.WOOD:
        equip(f)
    if f.players[i]['region'] == ms.GYM and played > 60 and room and not room.open:
        room.unlock('test')
    return False


def told(f, key):
    return all(f.has_read(i, key) for i in ((0,) if f.solo else (0, 1)))


COURSES = {
    'valley': Course({s: in_valley(s) for s in ('new', 'live', 'odd', 'choice', 'guard', 'farewell', 'kept', 'ruin', 'rest')},
                     lambda f: f.valley_phase() in ('ruin', 'rest', 'kept'), maps=(vw.VALLEY,)),
    'mountain': Course({s: on_mountain(s) for s in ('new', *nd.ORDER)}, lambda f: f.flags.get(nd.STEP) == 'done' and not f.north_supper(), mountain_hands, (nd.WIND,),
                       ((nd.WIND, BRIDGE),)),
    **{f'pines {z}': Course({s: in_school(s, z) for s in ('quiet', 'hide0', 'hide1', 'hide2', 'last', 'play', 'choice', 'together', 'stay')},
                            lambda f: f.school_over(), school_hands, (sc.FOREST, sc.SCHOOL),
                            ((sc.SCHOOL, sc.LAST_DOOR),)) for z in (sc.FOREST, sc.SCHOOL)},
    **{f'town {z}': Course({s: in_town(s, z) for s in maple.READ}, lambda f: told(f, ms.RAILS), town_hands,
                             (mt.TOWN, mt.LOBBY, ms.ROOF, mt.STATION))
       for z in (mt.TOWN, mt.LOBBY, ms.ROOF, ms.GYM, mt.STATION)},
}
# The last goal of the town is behind a door: from the roof to the page of the wristband.
WAY_OUT = Course({'after': in_town('after', mt.LOBBY)}, lambda f: any(p and p[0] == ms.BAND for p in f.panel))
STARTS = {'valley': COURSES['valley'], 'mountain': COURSES['mountain'], 'pines': COURSES[f'pines {sc.FOREST}'],
          'town': COURSES[f'town {mt.TOWN}'], 'way out of the tower': WAY_OUT}


class OpenPages(unittest.TestCase):
    def test_a_page_stays_whole_when_the_story_goes_on(self):
        for name, course in COURSES.items():
            with self.subTest(name):
                keep_open(self, course)


class GoNow(unittest.TestCase):
    def test_it_leads_to_the_end_alone_and_for_two(self):
        for name, course in STARTS.items():
            for solo in (True, False):
                for seed in range(1, 4 if FULL else 2):
                    with self.subTest(name, solo=solo, seed=seed):
                        go_now(self, course, solo, seed)


class InTheWay(unittest.TestCase):
    """What the end of "go now" says about a cell of the bridge that nobody can enter."""

    def bridge(self):
        f = on_mountain('done')(False)
        f.tick(.1)
        self.assertEqual([], still_closed(f, COURSES['mountain']))
        return f, max(BRIDGE), f.now

    def stands(self, f, at, leaves):
        begun = f.now
        f.north_plan = lambda key: (at if key == MUBO and f.now-begun < leaves else (38, 6), 'wait', 0)
        f.north_folk_of(MUBO).update(pos=center(*at), goal=at, path=[], moving=False)
        f.now += .3  # who stands where is worked out a few times in a second

    def test_a_thing_is_told_at_once(self):
        f, at, now = self.bridge()
        walls = f.walls
        f.walls = lambda i, z: {*walls(i, z), at}
        self.assertEqual(([('north_wind', at)], now), (still_closed(f, COURSES['mountain']), f.now))

    def test_whoever_stays_there_is_told_with_their_name(self):
        f, at, now = self.bridge()
        self.stands(f, at, 999)
        self.assertEqual([('north_wind', at, MUBO)], still_closed(f, COURSES['mountain']))
        self.assertGreaterEqual(f.now-now, WALKS)

    def test_whoever_walks_on_is_waited_for(self):
        f, at, now = self.bridge()
        self.stands(f, at, 3)
        self.assertEqual([], still_closed(f, COURSES['mountain']))
        self.assertGreater(f.now-now, 2)


class ByItself(unittest.TestCase):
    """The talks nobody has to ask for. The other tests press the button of the same talk and would not miss them."""

    def test_the_old_woman_is_met_at_the_grave(self):
        for solo in (True, False):
            with self.subTest(solo=solo):
                def make():
                    f = in_valley('odd')(solo)
                    f.flags[vw.SEEN_WELL] = '1'
                    return f
                x, y = vw.GRAVE_STAND
                comes(self, make, vw.VALLEY, (x+2, y+1), vw.GRAVE_TALK)

    def test_the_twins_speak_after_the_battle(self):
        for solo in (True, False):
            with self.subTest(solo=solo):
                def make():
                    f = in_town('before', ms.GYM)(solo)
                    for seen in f.seen:
                        seen['maple'] = '胜利'
                    f.tick(.1)  # the room of the gym is made when somebody is in it
                    f.gym_rooms[ms.GYM].unlock('test')
                    return f
                comes(self, make, ms.GYM, (ms.STAGE[0], ms.STAGE[1]+3), ms.ASKED)


if __name__ == '__main__':
    unittest.main()
