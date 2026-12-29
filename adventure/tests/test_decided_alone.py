"""One trainer settles a question for both while the friend is away: whoever had wanted something else is not
overruled by a single press, and hears what became of it. And after a defeat every text names the same level."""
import tempfile
import unittest

import test_north_story as north
import test_school_story as school
import test_valley_story as valley
from battle.readiness import BATTLE_SIZE, GOALS
from field.awake import tell_overruled
from i18n.catalog import translate
from rooms import saves
from stories import gym_practice
from stories.north_data import CHOICE, GO, SOUP, STAY, STEP
from stories.school import END, TOGETHER
from stories.school import STAY as GUARD
from test_saves import restored, room, write
from world.places import SPOTS
from world.regions import TOWN, center


def asleep(f, i=1):
    f.pressed_at = [f.now+9999]*2
    f.pressed_at[i] = f.now-9999


def heard(f, i):
    """Everything that waits to be read by this trainer or was said to them last."""
    return str(f.words[i])+str(f.notices[i])+(str(f.actions(i)) if f.panel[i] else '')


class Overruled(unittest.TestCase):
    def settle(self, f, press, page, settled, wish, result):
        """The friend has answered already and sleeps on another map; trainer 0 wants the opposite."""
        asleep(f)
        press()
        self.assertFalse(settled(), 'one press overruled the friend')
        text = str(page())
        self.assertIn(wish, text)
        self.assertIn('再选一次', text)
        press()
        self.assertTrue(settled())
        self.assertIn(result, heard(f, 1))

    def valley(self, mine, theirs):
        v = valley.Village()
        v.setUp()
        v.to_choice()
        v.f.players[0]['name'], v.f.players[1]['name'] = '甲', '乙'
        v.f.valley_votes[1] = theirs
        v.f.players[1].update(region=TOWN, pos=center(32, 30))
        v.look(0)
        return v

    def test_in_the_valley(self):
        for mine, theirs, wish, result in (('stop', 'stay', '留在这一天', '让九尾停下来'), ('stay', 'stop', '停下来', '留在这一天')):
            with self.subTest(mine):
                v = self.valley(mine, theirs)
                self.settle(v.f, lambda: v.pick(0, mine), lambda: v.text(0),
                            lambda: valley.V.CHOICE in v.f.flags or valley.V.FOX in v.f.flags, wish, result)

    def test_the_same_answer_counts_at_once(self):
        v = self.valley('stop', 'stop')
        asleep(v.f)
        v.pick(0, 'stop')
        self.assertEqual('stop', v.f.flags[valley.V.CHOICE])
        self.assertNotIn('你不在的时候', heard(v.f, 1))

    def test_a_friend_who_is_back_has_a_say_again(self):
        v = self.valley('stop', 'stay')
        asleep(v.f)
        v.pick(0, 'stop')
        v.f.pressed_at[1] = v.f.now
        v.pick(0, 'stop')
        self.assertNotIn(valley.V.CHOICE, v.f.flags)
        self.assertEqual('stay', v.f.valley_votes[1])

    def test_on_the_mountain(self):
        f = north.make(False, at=(45, 6))
        f.flags.update({STEP: 'soup', 'bridge': '通了'})
        north.put(f, 0, 45, 6)
        f.players[1].update(region=TOWN, pos=center(32, 30))
        f.n_votes[1] = STAY
        north.tap(f, 0, SOUP)
        self.settle(f, lambda: north.pick(f, 0, GO), lambda: f.actions(0)['text'], lambda: CHOICE in f.flags,
                    '留下来陪木伯', '带怪力一起走')

    def test_in_the_school(self):
        for mine, theirs, wish, result in ((GUARD, TOGETHER, '一起放学', '留下来看门'), (TOGETHER, GUARD, '留下来看门', '一起放学')):
            with self.subTest(mine):
                s = school.Friends()
                s.setUp()
                s.finds()
                s.duel()
                s.count()
                s.pick(1, theirs)
                s.f.players[1].update(region=TOWN, pos=center(32, 30))
                s.f.panel[1] = None
                self.settle(s.f, lambda: s.pick(0, mine), lambda: s.f.actions(0)['text'], lambda: END in s.f.flags, wish, result)


class Kept(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.room = room(folder.name)
        self.f = self.room.game.field
        self.f.panel, self.f.words = [None, None], [[], []]
        asleep(self.f)
        self.f.pressed_at[0] = self.f.now
        tell_overruled(self.f, 0, '让九尾停下来')

    def news(self, back):
        return [str(rows[0][1]) for _, rows in back.game.field.words[1] if '你不在的时候' in str(rows)]

    def test_it_is_read_after_the_room_was_closed_and_once_only(self):
        saves.checkpoint(self.room)
        back = restored(self.room.path)
        self.assertEqual(['你不在的时候，小0定下来了：让九尾停下来。'], self.news(back))
        self.assertIn('While you were away', translate(back.game.field.words[1][-1][1][0][1], 'en'))
        saves.checkpoint(back)  # not read yet: it stays
        self.assertEqual(1, len(self.news(restored(self.room.path))))
        back.game.field.words[1].clear()
        saves.checkpoint(back)
        self.assertEqual([], self.news(restored(self.room.path)))

    def test_saves_without_it_and_damaged_ones(self):
        whole = saves.snapshot(self.room)
        for bad in (None, 3, [], [[1, None]], ['x', {}], [[], [5, '']]):
            with self.subTest(bad):
                write(self.room.path, {k: x for k, x in whole.items() if k != 'decided'} if bad is None else dict(whole, decided=bad))
                self.assertEqual([], self.news(restored(self.room.path)))


class OneLevel(unittest.TestCase):
    def test_the_page_of_a_defeat_and_the_journal_agree(self):
        v = valley.Village()
        v.setUp()
        v.to_choice()
        v.vote('stop')
        f, key = v.f, 'village'
        f.gym_defeats[0][key] = 1
        goal = GOALS[key].level
        f.books[0][:] = [dict(f.books[0][0]) for _ in range(BATTLE_SIZE)]
        f.party[0][:] = range(BATTLE_SIZE)
        for level in range(3, SPOTS[key]['level']+1):
            for mon in f.books[0]:
                mon['level'] = level
            page, journal = str(f.after_loss(0, SPOTS[key])), str(gym_practice.advice(f, 0, key))
            with self.subTest(level=level, page=page, journal=journal):
                self.assertEqual(level < goal, gym_practice.untrained(f, 0, key))
                for text in (page, journal):
                    self.assertEqual(level < goal, '草' in text)
                    if level < goal:
                        self.assertIn(f'{goal} 级', text)
                self.assertNotIn(f"{SPOTS[key]['level']} 级", page)

    def test_somebody_at_home_would_do(self):
        v = valley.Village()
        v.setUp()
        v.to_choice()
        v.vote('stop')
        f = v.f
        f.books[0][:] = [dict(f.books[0][0], level=level) for level in (3, 6, 6, 6)]
        f.party[0][:] = [0, 1, 2, 3]
        self.assertIn('上场', str(f.after_loss(0, SPOTS['village'])))
        self.assertNotIn('级', str(f.after_loss(0, SPOTS['village'])))


if __name__ == '__main__':
    unittest.main()
