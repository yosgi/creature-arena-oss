"""Whoever steps aside in a scene (field/beside.py) stands still afterwards: from many places, alone and for two, nobody
walks to and fro while a page is open or a scene runs. Every talk with `aside` and every scene that asks by itself is here."""
import itertools
import random
import unittest
from collections import Counter

from field.beside import MOVES, in_way
from field.dialogue import asked, once_talks
from presses import FULL
from stories import maple_story as ms, maple_town as mt, north_data as nd, school as sc, valley_words as vw
from story_course import copy
from test_story_goes_on import COURSES, in_school, in_town, in_valley, on_mountain
from world.boxes import person
from world.places import SPOTS
from world.regions import cell, center, clear, route_by_cells

STEP = .05
SETTLED, WATCHED = 10, 4  # seconds until all stand still, and how long they are looked at after that
STARTS = 12 if FULL else 4  # places to begin from; without PRESSES=full each talk only in the first step that has it
POT = (32, 14)
NEAR = 8  # steps between the two: a companion on the other side of a house first has a long way back, once


def spots_near(f, z, u, v):
    """Free cells around a place in pixels."""
    walls, (a, b) = f.walls(0, z), cell([u, v])
    return [(x, y) for x in range(a-5, a+6) for y in range(b-4, b+5) if clear(center(x, y), z, walls)]


def walks(f, z, cells, luck, seconds, going=lambda: True, page=None):
    """Puts both somewhere, opens the page, lets time go by. Counts per seat how often they are sent, and pixels walked after SETTLED."""
    a, b = luck.sample(cells, 2)
    while not 0 < len(route_by_cells(center(*a), center(*b), z, f.walls(0, z))) <= NEAR:
        a, b = luck.sample(cells, 2)
    for i, at in enumerate((a, b)):
        f.stop(i)
        f.players[i].update(region=z, pos=center(*at), moving=False)
    for i in ((0,) if f.solo else (0, 1)) if page else ():
        f.open_talk(i, page)
    sent, late, send = Counter(), [0, 0], f.turn_aside

    def turn_aside(i, steps, look):
        sent[i] += 1
        return send(i, steps, look)
    f.turn_aside, begun = turn_aside, f.now
    while going() and f.now-begun < seconds:
        before = [list(p['pos']) for p in f.players]
        f.pressed_at = [f.now, f.now]
        f.tick(STEP)
        if f.now-begun > SETTLED:
            for i, p in enumerate(f.players):
                late[i] += abs(p['pos'][0]-before[i][0])+abs(p['pos'][1]-before[i][1])
    return (a, b), sent, late, f.now-begun


def at_the_grave(solo):
    """The old woman and the fox have reached the grave."""
    f = in_valley('odd')(solo)
    f.flags[vw.SEEN_WELL] = '1'
    return until(f, lambda: f.valley_granny.at(vw.GRAVE_STAND) and f.valley_fox.at(vw.FOX_GRAVE))


def at_home(solo):
    f = in_valley('kept')(solo)
    return until(f, lambda: f.valley_granny.there())


def in_class(solo):
    """It still sits there with those who asked it to stay."""
    f = in_school('stay', sc.SCHOOL)(solo)
    f.school_sits = {0} if solo else {0, 1}
    return f


def until(f, done):
    for _ in range(1200):
        if done():
            return f
        f.tick(STEP)
    raise AssertionError('it never comes to that')


# Talks that need more than a step of the story.
SPECIAL = {vw.GRAVE_TALK: at_the_grave, vw.STAY: at_home, sc.NORTH_TALK: in_class}


class Talks(unittest.TestCase):
    def test_everybody_stands_still_while_the_page_is_open(self):
        seen, talks = Counter(), {key: once for key, once in once_talks().items() if once.aside}
        for (name, course), solo in itertools.product(COURSES.items(), (True, False)):
            for step, make in course.states.items():
                start = make(solo)
                for _ in range(20):
                    start.tick(STEP)
                for key, once in talks.items():
                    if key not in SPECIAL and (FULL or not seen[key, solo]) and (not once.still or once.still(start, 0)):
                        self.look(seen, start, key, once, f'{name} {step}')
        for key, make in SPECIAL.items():
            for solo in (True, False):
                self.look(seen, make(solo), key, talks[key], 'special')
        self.assertEqual({(key, solo) for key in talks for solo in (True, False)}, set(seen), 'not all were looked at')

    def look(self, seen, start, key, once, where):
        luck, z = random.Random(5), start.players[0]['region']
        start.panel, start.words = [None, None], [[], []]
        if SPOTS.get(key, dict(z=z))['z'] != z:
            return
        first = copy(start)
        first.open_talk(0, key)
        aside = asked(once.aside, first, 0)
        if not aside or not aside.boxes:
            return
        box = aside.beside or aside.boxes[0]
        cells = spots_near(start, z, (box[0]+box[2])/2, box[3]-8)
        for _ in range(STARTS if len(cells) > 8 else 0):
            f = copy(start)
            at, sent, late, lasted = walks(f, z, cells, luck, SETTLED+WATCHED, lambda: f.panel[0] and f.panel[0][0] == key, key)
            if lasted < SETTLED+WATCHED:
                continue  # the page closed: they were too far away for it
            seen[key, start.solo] += 1
            with self.subTest(key, where=where, solo=start.solo, at=at):
                self.assertEqual([0, 0], [round(n) for n in late])
                self.assertLessEqual(max(sent.values(), default=0), MOVES)
                now = asked(once.aside, f, 0)
                self.assertEqual([], [i for i in (0, 1) if now and in_way(f.players[i]['pos'], now)])


class Starts(unittest.TestCase):
    """Places from which somebody once walked to and fro, in every run and not only with PRESSES=full."""

    def settles(self, make, key, at, most):
        f, luck = make(True), random.Random()
        for _ in range(20):
            f.tick(STEP)
        f.panel, f.words = [None, None], [[], []]
        luck.sample = lambda cells, n: at
        _, sent, late, lasted = walks(f, f.players[0]['region'], (), luck, SETTLED+WATCHED, lambda: f.panel[0] and f.panel[0][0] == key, key)
        with self.subTest(key, at=at):
            self.assertGreaterEqual(lasted, SETTLED+WATCHED)
            self.assertEqual([0, 0], [round(n) for n in late])
            self.assertLessEqual(max(sent.values(), default=0), most)

    def test_a_page_and_a_scene_ask_at_the_same_time(self):
        """The page about the way sent them to one side of the board, the walk over the bridge to the other, in turns."""
        for at in ((36, 17), (32, 18)), ((39, 19), (37, 19)), ((32, 17), (30, 14)):
            self.settles(on_mountain('walk'), ms.LOST, at, 2)

    def test_nobody_steps_aside_for_ninetales_while_it_walks_up(self):
        self.settles(in_valley('ruin'), vw.DAWN, ((11, 22), (17, 22)), 1)


class Scenes(unittest.TestCase):
    """Those that ask in every step by themselves."""

    def many(self, make, z, at, seconds=SETTLED+WATCHED, going=lambda f: True, still=True, page=None):
        luck = random.Random(7)
        for solo in (True, False):
            for _ in range(STARTS):
                f = make(solo)
                begun, sent, late, lasted = walks(f, z, spots_near(f, z, *at), luck, seconds, lambda: going(f), page)
                with self.subTest(solo=solo, at=begun):
                    self.assertGreater(lasted, SETTLED)
                    self.assertLessEqual(max(sent.values(), default=0), MOVES)
                    if still:
                        self.assertEqual([0, 0], [round(n) for n in late])

    def test_the_walk_over_the_bridge(self):
        # They may be asked for the bridge and once more for the yard in the north.
        self.many(on_mountain('walk'), nd.WIND, (780, 372), 30, lambda f: f.north_step() == 'walk', still=False)
        self.many(on_mountain('walk'), nd.WIND, (780, 220), 30, lambda f: f.north_step() == 'walk', still=False)

    def test_the_pot_of_aron(self):
        def make(solo):
            f = on_mountain('gather')(solo)
            f.n_pot = list(center(*POT))
            f.n_aron.update(mode='eat', t=f.now, pos=[f.n_pot[0]+15, f.n_pot[1]], moving=False)
            tick = f.tick

            def eats(dt):
                f.n_aron.update(mode='eat', t=f.now)  # for as long as somebody looks
                tick(dt)
            f.tick = eats
            return f
        self.many(make, nd.WIND, center(*POT))

    def test_the_lady_with_the_wristbands(self):
        def make(solo):
            f = in_town('after', mt.LOBBY)(solo)
            f.town_offer = [f.now, None]
            return f
        self.many(make, mt.LOBBY, ms.LADY, going=lambda f: f.panel[0], page=ms.BAND)

    def test_the_shade_in_the_last_classroom(self):
        x0, y0, x1, y1 = person(40, 10)
        self.many(in_school('choice', sc.SCHOOL), sc.SCHOOL, ((x0+x1)/2, y1), going=lambda f: f.panel[0], page=sc.GHOST)


if __name__ == '__main__':
    unittest.main()
