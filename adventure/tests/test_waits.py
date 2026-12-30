"""Nobody waits longer than the shared rule says for a friend who has put the controller down
(field/awake.py): the places in the stories that ask about both trainers at once, and a search for new ones."""
import ast
import unittest
from pathlib import Path

from field.awake import awake
from field.together import AWAY
from rooms.session import Adventure
from stories import story_order
from stories.fog_data import EVENING, WOODS
from stories.lake import LAKE, LAPRAS
from stories.ranch import RETURN


STORIES = Path(story_order.__file__).parent
# The stories of the maps that are finished. Add those of a chapter when its map is rebuilt.
FILES = ('tide', 'dragon_photo', 'meadow', 'ranch', 'lake', 'fog', 'bay', 'north', 'egg', 'school', 'pines', 'story_order', 'valley', 'maple', 'sprout')
# What says that somebody is busy.
BUSY = {'panel', 'attends', 'owes', 'results', 'fights', 'busy', 'has_read', 'reads_own', 'bay_occupied', 'fog_free',
        'lake_calm', 'lake_free', 'tide_free_hands', 'egg_free', 'free_to_doze', 'words', 'unread'}
RULE = {'awake', 'waits_for'}
# file.function: why it need not ask the rule. A new wait belongs under the rule, not in here.
NO_WAIT = {
    'bay.bay_view': 'only drawn', 'fog.fog_spot': 'only drawn',
    'bay_folk.bay_folk_goal': 'where the villagers stand while the page about their homes is open',
    'bay_folk.tick_bay_folk': 'a villager stands still while spoken to', 'meadow_folk.folk_held': 'the same',
    'north_folk.north_folk_held': 'the same', 'lake_folk.lake_folk_held': 'the same', 'lake_hut.tick_lake_hut': 'the same', 'meadow_flour.road_pace': 'the same',
    'tide_scenes.qiao_wanted': 'he stands there while the page about him is open',
    'tide_scenes.clear_picture': 'steps aside for that page', 'lake_stage.lake_meets': 'counts an open page as seen',
    'egg_hints.egg_listen': 'any one who hears it is enough',
    'tide_scenes.tide_resume': 'both write the letters with their own hands; nothing else waits for them',
    'tide.tide_practice_step': 'a battle is no sleep; the results ask the rule',
    'bay_scenes.tick_bay_after': 'whether both have read the farewell; the waits ask the rule',
    'fog.fog_settle': 'whether the last page has come; the wait asks the rule',
    'fog_apart.fog_part': 'whether they arrive together; SLOWER and STUCK end every wait',
    'bay_folk.bay_make_room': 'a villager stands one step aside for that page; nobody waits for them',
    'fog.fog_weezing_gone': 'how long it is still seen after the battle; the way on is open at once',
    'lake_stage.tick_lake_side': 'only remembers who stood on the left before the battle',
    'lake_stage.lake_audience': 'those it waits for were chosen by the rule before',
    'meadow.close_road_result': 'ends after 10 seconds (tick_road_move)', 'meadow.hands_wait': 'ends after PAGE_TIME',
    'meadow_flour.tick_cart': 'ends after READING', 'meadow.crowd_watches': 'who still looks at it',
    'meadow.tick_crowd': 'ends after CROWD_TIME', 'valley.valley_view': 'only drawn',
    'valley_folk.tick_valley_folk': 'they stand still while spoken to',
    'maple_story.tick_maple_talks': 'both look north while a page about it is open',
    'maple_story.tick_band': 'when the lady goes back to her desk',
    'north.north_away': 'only drawn: where Machamp is still seen while its last words are read',
    'school.school_sitting': 'only drawn and heard: it sits in class while the page about it is open',
    'school.tick_school': 'steps aside for that page'}


def names(node):
    return {n.attr if isinstance(n, ast.Attribute) else n.id for n in ast.walk(node) if isinstance(n, (ast.Attribute, ast.Name))}


def waits(source):
    """The functions that ask with any() or all() whether one of the two is busy, without the shared rule."""
    return {f.name for f in ast.walk(ast.parse(source)) if isinstance(f, ast.FunctionDef) for n in ast.walk(f)
            if isinstance(n, ast.Call) and isinstance(n.func, ast.Name) and n.func.id in ('any', 'all')
            and names(n) & BUSY and not names(n) & RULE}


class NewWaits(unittest.TestCase):
    def test_every_wait_asks_the_shared_rule(self):
        found = {f'{path.stem}.{name}' for path in STORIES.glob('*.py') if path.stem.startswith(FILES)
                 for name in waits(path.read_text(encoding='utf-8'))}
        self.assertEqual(set(NO_WAIT), found, 'use waits_for (field/awake.py), or say here why nobody waits')

    def test_the_search_sees_one(self):
        self.assertEqual({'a'}, waits(
            'def a(s): return any(s.panel[i] for i in s.here)\n'
            'def b(s): return any(s.panel[i] and waits_for(s, i) for i in s.here)\n'
            'def c(s): return any(p["region"] == 3 for p in s.players)'))


def game():
    g = Adventure()
    g.players[0]['name'], g.players[1]['name'] = '甲', '乙'
    g.open_picker()
    for i in (0, 1):
        g.choose(i, [i])
    f = g.field
    f.panel, f.unread, f.cards_due = [None, None], [[], []], [False, False]
    f.now += 1000
    return f


class Asleep(unittest.TestCase):
    """The friend, seat 1, has something open: it counts until they have pressed nothing for AWAY seconds."""

    def setUp(self):
        self.f = game()

    def both_ways(self, held, free=False):
        """held(): what the story does while it waits for the friend, free: what it does once they sleep."""
        f = self.f
        f.pressed_at = [f.now, f.now]
        waiting = held()
        f.pressed_at = [f.now, f.now-AWAY-1]
        self.assertTrue(awake(f, 0) and not awake(f, 1))
        self.assertNotEqual(waiting, free)
        self.assertEqual(free, held())

    def test_the_thanks_on_the_ranch(self):
        self.f.results[1] = dict(ranchStory=RETURN)
        self.both_ways(self.f.ranch_winning)

    def test_the_rainbow_at_the_lake(self):
        f = self.f
        for p in f.players:
            p['region'] = LAKE
        f.flags[LAPRAS], f.sky, f.panel[1] = '1', '小雨', ('spring', 1)
        self.both_ways(f.lake_bow, True)

    def test_the_goal_after_the_first_victory(self):
        f = self.f
        f.tide_story['active'], f.results[1] = True, dict(outcome='A')
        f.tide_practised = lambda: True

        def step():
            f.flags.pop('tide_practised', None)
            before = dict(f.flags)
            f.tide_practice_step()
            return f.flags == before
        self.both_ways(step)

    def test_the_news_of_an_open_road(self):
        f = self.f
        f.tide_story['active'], f.panel[1] = True, ('spring', 1)
        f.order_stage, f.reached_zones = lambda: 1, lambda: set()
        f.busy, f.talk_coming = lambda i: bool(f.panel[i]), lambda i: False

        def told():
            f.order_told = 0
            f.tick_order()
            return f.order_told
        self.both_ways(told, 1)

    def test_the_evening_that_comes_back(self):
        f = self.f
        for p in f.players:
            p['region'] = WOODS
        f.panel[1] = ('fog_wick', 1)
        f.fog_celebi, asked = lambda i: 0, []
        f.egg_tell = lambda *row: asked.append(row) or True

        def begins():
            f.fog_asked = [0, f.now+9]
            f.fog_ask_egg()
            return not f.fog_asked
        self.both_ways(begins, True)
        self.assertEqual([(EVENING, 0, 0)], asked)

    def test_the_greeting_of_ampharos(self):
        f = self.f
        f.tide_story.update(active=True, choice=['keep', 'keep'])
        f.near_dragon = lambda i, far: True
        f.panel[1] = ('tide_post', 1)
        f.busy = lambda i, include_walk=True: bool(f.panel[i])

        def greets():
            f.dragon_act, f.dragon_armed, f.dragon_rest = None, [True, True], 0
            f.tick_dragon()
            return bool(f.dragon_act)
        self.both_ways(greets, True)


if __name__ == '__main__':
    unittest.main()
