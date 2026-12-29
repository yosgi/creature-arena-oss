"""A talk said only once comes back to a trainer whose connection broke before its end
(field/dialogue.py, `once` in stories/episode.py)."""
import ast
import unittest
from types import SimpleNamespace
from unittest.mock import patch

import story_talks
from field.dialogue import RETURNS
from field.wild import Field
from rooms import saves
from rooms.room import join, leave
from stories import bay_data, fog, lake, north_data, ranch, registry, school, valley
from stories.dragon_photo import PHOTO_FLAG
from stories.episode import Once
from test_growth import Peer
from test_rewind import Rooms
from world.places import SPOTS
from world.regions import TOWN, Z, center, region_id

RANCH = Z('ranch')


class Talks(Rooms):
    async def start(self, solo=False):
        self.app['rooms'].clear()
        self.app['creates'].clear()
        self.room, self.peers, self.seats = await self.open(solo)
        self.field.tide_story['opening'] = [True, True]
        self.field.sky = 'clear'
        return self.field

    @property
    def field(self):
        return self.room.game.field

    def key(self, i=0):
        panel = self.field.panel[i]
        return panel and panel[0]

    def steps(self, seconds=1):
        for _ in range(int(seconds/.075)+1):
            self.room.game.tick(.075)

    def press(self, action, value=None, i=0):
        self.send(self.room, i, action, value)

    def read(self, i=0):
        """Read to the end and close it with its button, or without one."""
        point = self.field.point_of(i)
        if point['buttons']:
            self.press('resolve', [point['ticket'], point['buttons'][0][0]], i)
        else:
            self.press('dismiss', point['ticket'], i)

    def drop(self, i=0):
        leave(self.seats[i])

    async def back(self, i=0):
        self.peers[i] = Peer()
        code = next(c for c, r in self.app['rooms'].items() if r is self.room)
        self.seats[i] = await join(self.app, self.peers[i], dict(code=code, key=self.room.tokens[i]), 'x')

    async def restart(self, seats=(0,)):
        """The server starts again: the room comes from its save."""
        code = next(c for c, r in self.app['rooms'].items() if r is self.room)
        keys = self.room.tokens[:]
        self.code = code
        self.app['rooms'].clear()
        for i in seats:
            self.peers[i] = Peer()
            self.seats[i] = await join(self.app, self.peers[i], dict(code=code, key=keys[i]), 'x')
        self.room = self.seats[seats[0]].room


class ComesBack(Talks):
    async def test_every_talk_of_tide_town_and_the_road(self):
        for key in ('tide_opening', 'tide_reveal', 'tide_departure', 'tide_outcome', 'meadow_result',
                    'dragon_print'):
            for solo in (True, False):
                with self.subTest(key, solo=solo):
                    f = await self.start(solo)
                    f.tide_open(0, key)
                    self.steps()
                    before = f.point_of(0)
                    self.drop()
                    self.assertIsNone(self.key())
                    self.steps(3)
                    await self.back()
                    self.assertEqual(key, self.key())
                    after = f.point_of(0)
                    self.assertEqual(before['dialogue'], after['dialogue'])
                    self.assertEqual(before['buttons'], after['buttons'])
                    # A new ticket: the page starts at the first line.
                    self.assertGreater(after['ticket'], before['ticket'])
                    self.read()
                    self.steps(3)
                    self.drop()
                    await self.back()
                    self.steps(3)
                    self.assertNotEqual(key, self.key())

    async def test_the_opening_is_written_down_once_when_it_is_read(self):
        f = await self.start(solo=True)
        f.tide_story['opening'] = [False, False]
        line = '从潮汐镇出发'
        count = lambda: sum(line in str(row) for row in self.field.log[0])
        f.tide_open(0, 'tide_opening')
        for _ in range(4):
            self.drop()
            await self.back()
        self.assertEqual(0, count())
        await self.restart()
        self.steps()
        # Both the story and the save bring it back: one page all the same.
        self.assertEqual('tide_opening', self.key())
        self.read()
        self.steps(2)
        self.assertIsNone(self.key())
        self.assertEqual(1, count())
        self.assertEqual([[], []], self.field.unread)

    async def test_nothing_is_given_or_noted_again(self):
        f = await self.start()
        f.tide_story.update(met=True, accepted=True)
        f.tide_reveal(0)
        f.stow(0, 'bread', 3)
        have = lambda: (self.field.log, self.field.life.bags, self.field.life.coins, self.field.life.wardrobe,
                        self.field.keepsakes, self.field.flags)
        before = str(have())
        for _ in range(3):
            self.drop()
            self.steps()
            await self.back()
            self.steps()
        self.assertEqual('tide_reveal', self.key())
        self.assertEqual(before, str(have()))

    async def test_the_news_of_haiyin_after_a_restart_at_the_result(self):
        f = await self.start()
        f.results[0] = dict(outcome='A', tideStory=True)
        self.drop(0)
        self.drop(1)
        await self.restart((0, 1))
        self.assertEqual('tide_reveal', self.key())
        self.assertTrue(self.field.tide_story['heard'])
        for log in self.field.log:
            self.assertEqual(1, str(log).count('至今没有回来'))

    async def test_dropping_again_and_again_leaves_one(self):
        f = await self.start()
        f.tide_reveal(0)
        for _ in range(4):
            self.drop()
            await self.back()
        self.drop()
        self.assertEqual(['tide_reveal'], [row[0] for row in self.field.unread[0]])
        await self.back()
        self.read()
        self.steps(3)
        self.assertIsNone(self.key())
        self.assertEqual([[], []], self.field.unread)

    async def test_two_talks_keep_their_order(self):
        f = await self.start()
        f.tide_reveal(0)
        self.drop()
        f.players[0]['battling'] = True
        await self.back()
        self.assertIsNone(self.key())
        f.tide_open(0, 'dragon_print')
        self.drop()
        f.players[0]['battling'] = False
        await self.back()
        self.assertEqual('tide_reveal', self.key())
        self.read()
        self.steps(.1)
        self.assertEqual('dragon_print', self.key())
        self.read()
        self.steps(1)
        self.assertIsNone(self.key())

    async def test_closing_it_counts_as_read_as_before(self):
        f = await self.start()
        f.tide_reveal(0)
        self.press('dismiss', f.panel[0][1])
        self.drop()
        await self.back()
        self.steps(2)
        self.assertIsNone(self.key())

    async def test_a_page_that_replaces_another_goes_on(self):
        f = await self.start()
        f.tide_reveal(0)
        panel = f.panel[0]
        first = self.seats[0]
        await self.back()
        leave(first)
        self.steps()
        self.assertEqual(panel, f.panel[0])
        self.assertEqual([[], []], f.unread)

    async def test_words_that_can_be_heard_again_do_not_come_by_themselves(self):
        f = await self.start()
        f.tide_open(0, 'tide_quest')
        self.drop()
        await self.back()
        self.steps(2)
        self.assertIsNone(self.key())

    async def test_the_question_at_the_supper_table_is_asked_there_again(self):
        """The friend wanted something else and is gone. The page that asks once more says so, and says it again to
        whoever lost the connection over it, at the table and not by itself."""
        for mine, theirs, wish in ((north_data.STAY, north_data.GO, '想带怪力一起走'), (north_data.GO, north_data.STAY, '想让怪力留下来')):
            with self.subTest(mine):
                f = await self.start()
                f.flags.update({north_data.STEP: 'soup', 'north_met': 1, 'bridge': '1'})
                for i, x in enumerate((45, 47)):
                    f.players[i].update(region=Z('north_wind'), pos=center(x, 6))
                    f.pressed_at[i] = f.now
                    f.seen[i][north_data.MEET] = 1
                    f.panel[i] = None
                f.tide_open(1, north_data.SOUP)
                self.press('resolve', [f.point_of(1)['ticket'], theirs], 1)
                self.assertEqual(theirs, f.n_votes[1])
                self.drop(1)
                f.tide_open(0, north_data.SOUP)
                self.press('resolve', [f.point_of(0)['ticket'], mine])
                self.assertNotIn(north_data.CHOICE, f.flags)
                self.assertEqual(north_data.SOUP, self.key())
                asked = str(f.point_of(0)['text'])
                self.assertIn(wish, asked)
                self.assertIn('再选一次', asked)
                self.drop()
                await self.back()
                self.steps(1)
                self.assertIsNone(self.key())
                f.inspect(0, north_data.SOUP)
                self.assertEqual(asked, str(f.point_of(0)['text']))
                self.press('resolve', [f.point_of(0)['ticket'], mine])
                self.assertEqual(mine, f.flags[north_data.CHOICE])


class Waits(Talks):
    async def test_for_the_end_of_a_battle_and_of_a_result(self):
        f = await self.start()
        f.tide_reveal(0)
        self.drop()
        with patch.object(f, 'can_read', lambda i: False):
            await self.back()
            self.steps(2)
            self.assertIsNone(self.key())
            self.assertEqual(1, len(f.unread[0]))
        self.steps(.1)
        self.assertEqual('tide_reveal', self.key())
        # Each reason alone.
        self.drop()
        await self.back()
        self.assertEqual('tide_reveal', self.key())
        f.panel[0] = None
        self.assertTrue(f.can_read(0))
        for part, busy in (('fights', SimpleNamespace(seats=[0])), ('results', dict(outcome='A')),
                           ('panel', ('tide_quest', 1)), ('offline', True)):
            with self.subTest(part):
                row = getattr(f, part)
                old, row[0] = row[0], busy
                self.assertFalse(f.can_read(0))
                row[0] = old
        with patch.object(f, 'held', lambda i: True):
            self.assertFalse(f.can_read(0))

    async def test_what_is_told_meanwhile_comes_after_it(self):
        f = await self.start()
        f.tide_reveal(0)
        f.tell(0, (('乔叔', '拿着。'),), both=False)
        self.drop()
        await self.back()
        self.assertEqual('tide_reveal', self.key())
        self.read()
        self.steps(.1)
        self.assertEqual('word', self.key())

    async def test_the_picture_is_dark_when_it_opens(self):
        """The page holds back everything while its picture is dark (web/world/arrival.js, shown by
        test_arrival.py), so the trainer gets the first line. Dropping out in the dark is no reading."""
        f = await self.start()
        f.tide_reveal(0)
        self.drop()
        with patch.object(f, 'arrival', wraps=f.arrival) as arrival:
            await self.back()
        arrival.assert_called_once_with(0)
        self.assertEqual('tide_reveal', self.key())
        self.drop()
        await self.back()
        self.assertEqual('tide_reveal', self.key())


class Fits(Talks):
    async def test_not_on_another_map(self):
        f = await self.start()
        f.tide_reveal(0)
        self.drop()
        for p in f.players:
            p['region'] = RANCH
        await self.back()
        self.steps()
        self.assertIsNone(self.key())
        for p in f.players:
            p['region'] = TOWN
        self.steps()
        self.assertEqual('tide_reveal', self.key())  # but when they return there

    async def test_not_when_the_story_went_on(self):
        def ahead(f, key):
            if key == 'tide_reveal':
                f.tide_story['choice'] = ['give', 'give']
            elif key == ranch.CALL:
                f.flags[ranch.CHOICE] = 'refused'
            elif key == ranch.EVIDENCE:
                f.flags[ranch.FRAUD] = '1'
            elif key == 'tide_outcome':
                f.flags[PHOTO_FLAG] = '1'
                f.tide_story['photo'] = dict(looks=[], fed=True)
        for key in ('tide_reveal', ranch.CALL, ranch.EVIDENCE, 'tide_outcome'):
            with self.subTest(key):
                f = await self.start()
                f.tide_open(0, key)
                self.drop()
                ahead(f, key)
                await self.back()
                self.steps()
                self.assertNotEqual(key, self.key())
                self.assertEqual([[], []], f.unread)

    async def test_the_call_of_the_ranch(self):
        f = await self.start()
        man = SPOTS[ranch.FRAUD]
        f.players[0].update(region=RANCH, pos=center(man['x'], man['y']+2))
        with patch.object(f, 'ranch_visible', lambda key: True):
            # However the story notices the trainer: on entering, or once they are in sight.
            for crossed in registry.hooks('crossed'):
                crossed(f, 0, TOWN, RANCH)
            self.steps(.2)
            self.assertEqual(ranch.CALL, self.key())
            self.drop()
            await self.back()
            self.assertEqual(ranch.CALL, self.key())

    async def test_the_words_of_the_first_time(self):
        """Pressing the place again would give other words."""
        f = await self.start()
        f.flags[fog.START] = '1'
        for key in fog.HEARD:
            f.tide_open(0, key)
            f.fog_more[0] = key
            rows = f.actions(0)['dialogue']
            self.drop()
            await self.back()
            self.assertEqual(key, self.key())
            self.assertIsNone(f.fog_more[0])
            self.assertNotEqual(rows, f.actions(0)['dialogue'])  # not the lines behind "talk more"
            f.panel[0] = None
        f.flags[fog.THIN] = '1'
        f.tide_open(0, fog.LEAD)
        self.drop()
        await self.back()
        self.assertIsNone(self.key())
        # The aunt of the bay tells it at length once.
        f.bay_mode[0] = None
        f.tide_open(0, bay_data.AUNT)
        self.assertIsNone(f.open_once(0))
        f.bay_mode[0] = 'first'
        self.assertEqual(bay_data.AUNT, f.open_once(0))
        long = f.actions(0)['dialogue']
        self.drop()
        f.bay_mode[0] = None
        await self.back()
        self.assertEqual(long, f.actions(0)['dialogue'])
        # The flower of the old woman in the valley.
        f.tide_open(0, valley.GRANNY)
        self.assertIsNone(f.open_once(0))
        f.valley_again[0] = f.panel[0][1]
        flower = f.actions(0)['dialogue']
        self.drop()
        await self.back()
        self.assertEqual(flower, f.actions(0)['dialogue'])

    async def test_a_beaten_man_waits_until_he_was_heard(self):
        f = await self.start(solo=True)
        key = bay_data.WEST
        spot = SPOTS[key]
        f.players[0].update(region=bay_data.BAY, pos=center(spot['x'], spot['y']+1))
        f.flags[key+bay_data.WON] = '1'
        f.bay_leave[key] = None
        f.tide_open(0, key)
        self.drop()
        f.tick_bay()
        self.assertIsNone(f.bay_leave[key])
        await self.back()
        self.assertEqual(key, self.key())
        self.press('dismiss', f.panel[0][1])
        f.tick_bay()
        self.assertIsNotNone(f.bay_leave[key])

    async def test_dropping_during_the_scene_before_the_talk(self):
        f = await self.start()
        f.players[0].update(region=school.FOREST, pos=center(10, 10))
        f.flags[school.START] = '1'
        f.school_play('theft', 0, [0], school.STOLEN_TALK)
        self.drop()
        self.steps(school.SCENES['theft']+1)
        self.assertEqual([school.STOLEN_TALK], [row[0] for row in f.unread[0]])
        await self.back()
        self.assertEqual(school.STOLEN_TALK, self.key())


    async def test_a_mistake_of_a_story_keeps_nobody_out(self):
        f = await self.start()
        for part in ('first', 'still'):
            with self.subTest(part), patch.dict(registry.ONCE, tide_reveal=Once(**{part: lambda *a: 1/0})):
                f.tide_reveal(0)
                with self.assertLogs(level='ERROR'):
                    self.drop()
                    await self.back()
                self.assertIsNone(self.key())
        self.assertFalse(self.seats[0].closed)


class Friends(Talks):
    async def share(self):
        """Seat 0 speaks, seat 1 listens."""
        f = await self.start()
        f.players[1].update(region=TOWN)
        f.tide_reveal(0)
        self.steps(.2)
        self.assertEqual(0, f.listen[1])
        f.point_of(1)  # the page of the listener
        return f

    async def test_a_listener_reads_it_alone(self):
        f = await self.share()
        speaker = f.panel[0]
        self.drop(1)
        self.steps(1)
        await self.back(1)
        self.assertEqual('tide_reveal', self.key(1))
        self.assertIsNone(f.listen[1])
        self.assertEqual(speaker, f.panel[0])
        self.steps(1)
        self.read(1)
        self.steps(1)
        self.assertIsNone(f.panel[1])
        self.assertEqual(speaker, f.panel[0])  # the speaker reads on
        self.read(0)
        self.steps(1)
        self.assertEqual([None, None], f.panel)

    async def test_a_friend_still_reading_is_not_disturbed(self):
        f = await self.share()
        rows = f.point_of(1)['dialogue']
        self.drop(0)
        self.steps(1)
        self.assertEqual(rows, f.point_of(1)['dialogue'])
        await self.back(0)
        self.steps(1)
        self.assertEqual('tide_reveal', self.key(0))
        self.assertEqual(rows, f.point_of(1)['dialogue'])
        self.press('dismiss', f.panel[1][1], 1)
        self.steps(2)
        self.assertIsNone(f.panel[1])  # and does not hear it a second time
        self.assertEqual('tide_reveal', self.key(0))

    async def test_a_friend_who_has_read_it_is_not_called_back(self):
        f = await self.share()
        self.drop(0)
        self.steps(1)
        self.press('dismiss', f.panel[1][1], 1)
        await self.back(0)
        self.steps(2)
        self.assertEqual('tide_reveal', self.key(0))
        self.assertIsNone(f.panel[1])

    async def test_a_listener_who_drops_after_the_speaker_closed_it(self):
        f = await self.share()
        self.press('dismiss', f.panel[0][1], 0)
        self.steps(1)
        self.assertIsNotNone(f.leftover[1])
        self.drop(1)
        await self.back(1)
        self.assertEqual('tide_reveal', self.key(1))
        self.steps(1)
        self.assertIsNone(f.panel[0])

    async def test_both_drop(self):
        f = await self.share()
        self.drop(0)
        self.drop(1)
        await self.back(1)
        await self.back(0)
        self.steps(1)
        self.assertEqual(['tide_reveal']*2, [self.key(0), self.key(1)])
        self.assertEqual([None, None], f.listen)

    async def test_a_listener_of_words_only_the_first_time(self):
        """What is said only once depends on the speaker, also when the speaker is gone already."""
        f = await self.start()
        for i in (0, 1):
            f.players[i].update(region=valley.VALLEY, pos=center(20, 32))
        f.tide_open(0, valley.GRANNY)
        f.valley_again[0] = f.panel[0][1]
        with patch.object(f, 'can_listen', lambda j, i: True):
            f.tick_dialogue()
        self.assertEqual(valley.GRANNY, f.open_once(1))
        f.panel[0] = None
        self.assertEqual(valley.GRANNY, f.open_once(1))


class Saved(Talks):
    async def test_a_restart_brings_it_back(self):
        for left in (True, False):  # the connection broke first, or the server just stopped
            with self.subTest(left=left):
                f = await self.start(solo=True)
                f.tide_reveal(0)
                if left:
                    self.drop()
                else:
                    self.room.save()
                await self.restart()
                self.assertIsNot(f, self.field)
                self.assertEqual('tide_reveal', self.key())
                self.read()
                self.steps(1)
                self.room.save()
                await self.restart()
                self.steps(1)
                self.assertIsNone(self.key())

    async def test_for_both_trainers(self):
        f = await self.start()
        f.tide_reveal(0)
        self.steps(.2)
        self.drop(0)
        self.drop(1)
        await self.restart((1, 0))
        self.steps(1)
        self.assertEqual(['tide_reveal']*2, [self.key(0), self.key(1)])

    async def test_a_friend_who_has_read_it_is_left_alone_after_a_restart(self):
        f = await self.start()
        f.tide_reveal(0)
        self.steps(.2)
        self.press('dismiss', f.panel[1][1], 1)
        self.drop(0)
        self.drop(1)
        await self.restart((1, 0))
        self.steps(1)
        self.assertEqual('tide_reveal', self.key(0))
        self.assertIsNone(self.key(1))

    async def test_the_talk_after_a_result_that_was_not_closed(self):
        f = await self.start(solo=True)
        for mark, value, key in (('tideStory', True, 'tide_reveal'), ('meadowStory', True, 'meadow_result'),
                                 ('lakeStory', lake.AFTERMATH, lake.AFTERMATH)):
            f.results[0] = {'outcome': 'A', mark: value}
            self.assertEqual([[(key, TOWN, 0)], []], f.unread_talks())

    async def test_old_and_broken_saves(self):
        f = await self.start(solo=True)
        data = saves.snapshot(self.room)
        self.assertEqual([[], []], data['unread'])
        for bad in (None, 3, 'x', {}, [None, 4], [[1, ['tide_reveal'], ['nobody', 'tide_town'],
                                                   ['tide_reveal', 'nowhere'], [3, 4],
                                                   ['tide_reveal', 'tide_town', -1], [['x'], 'tide_town', 0],
                                                   ['tide_reveal', 'tide_town', 'often'],
                                                   ['tide_reveal', 'tide_town', RETURNS]]]):
            with self.subTest(bad):
                f.load_unread(bad)
                self.assertEqual([[], []], f.unread)
        f.load_unread([[['tide_reveal', 'tide_town', 2]]*2])
        self.assertEqual([[['tide_reveal', TOWN, 0]], []], f.unread)

    async def test_no_talk_of_the_town_in_a_save_where_its_story_never_began(self):
        """There is no page for it then: it is forgotten quietly, not opened and then dropped with an error."""
        town = next(e for e in registry.EPISODES if e.name == 'tide')
        for solo in (True, False):
            for key in town.once:
                with self.subTest(key, solo=solo):
                    f = await self.start(solo)
                    f.tide_story['active'] = False
                    f.panel[:], f.unread[0] = [None, None], [[key, TOWN, 0]]
                    self.assertEqual(key, saves.snapshot(self.room)['unread'][0][0][0])
                    self.room.save()
                    with self.assertNoLogs(level='ERROR'):
                        await self.restart((0,) if solo else (0, 1))
                        self.steps(3)
                    self.assertFalse(self.field.tide_story['active'])
                    self.assertIsNone(self.key())
                    self.assertEqual([[], []], self.field.unread)


class GoesBack(Talks):
    """An error in the room (rooms/rewind.py)."""

    def breaks(self):
        self.assertTrue(self.room.rewind.back())

    async def test_what_was_read_stays_read(self):
        f = await self.start()
        f.tide_open(0, 'tide_departure')
        self.room.rewind.take()  # the page is open in this copy
        self.press('dismiss', f.panel[0][1])
        self.assertEqual('tide_departure', self.room.rewind.last.game().field.panel[0][0])
        self.breaks()
        self.assertIsNot(f, self.field)
        self.steps(2)
        self.assertNotEqual('tide_departure', self.key())
        self.assertEqual([[], []], self.field.unread)
        # What closing it wrote down is there as well.
        self.assertEqual([True, True], self.field.tide_story['departure'])

    async def test_what_was_read_after_coming_back_stays_read(self):
        f = await self.start()
        f.tide_reveal(0)
        self.drop()
        self.room.rewind.take()  # it is still to be read in this copy
        copy = self.room.rewind.last
        await self.back()
        self.read()
        self.room.rewind.last = copy
        self.breaks()
        self.steps(2)
        self.assertNotEqual('tide_reveal', self.key())
        self.assertEqual([[], []], self.field.unread)

    async def test_what_waited_still_comes_back(self):
        f = await self.start()
        f.tide_reveal(0)
        self.drop()
        self.room.rewind.take()
        self.breaks()
        await self.back()
        self.assertEqual('tide_reveal', self.key())

    async def test_the_talk_of_the_step_that_failed_does_not(self):
        """It may be the mistake itself."""
        f = await self.start()
        f.tide_reveal(0)
        self.room.rewind.take()
        self.breaks()
        self.steps(1)
        self.assertIsNone(self.key())
        self.assertEqual([[], []], self.field.unread)

    async def test_an_action_that_fails_leaves_the_page_open(self):
        f = await self.start()
        f.tide_open(0, 'tide_departure')
        with patch.object(Field, 'tide_dismiss', lambda *a: 1/0), self.assertLogs(level='ERROR'):
            self.press('dismiss', f.panel[0][1])
        self.assertEqual('tide_departure', self.key())
        self.press('dismiss', self.field.panel[0][1])
        self.assertIsNone(self.key())


class AlwaysOpens(Talks):
    """Whatever is wrong with a talk, the save can be opened and played on."""

    def bad_step(self):
        old = Field.tick_dialogue

        def tick(f):
            if any(p and p[0] == 'tide_reveal' for p in f.panel):
                raise KeyError('bug')
            return old(f)
        return patch.object(Field, 'tick_dialogue', tick)

    def bad_page(self):
        old = Field.tide_point

        def point(f, i, key, ticket):
            if key == 'tide_reveal':
                raise KeyError('bug')
            return old(f, i, key, ticket)
        return patch.object(Field, 'tide_point', point)

    async def lives(self):
        """The room runs in the loop of the server and is not closed."""
        self.assertFalse(await self.run_for(lambda: not self.app['rooms'], 25))
        self.room.game.view(0)

    async def test_a_step_that_fails_while_it_is_open(self):
        for solo in (True, False):
            with self.subTest(solo=solo), self.bad_step(), self.assertLogs(level='ERROR'):
                f = await self.start(solo)
                f.tide_reveal(0)
                await self.lives()
                self.assertIsNone(self.key())
                self.drop()
                await self.restart()
                await self.lives()
                self.assertIsNone(self.key())

    async def test_a_page_that_fails(self):
        with self.bad_page(), self.assertLogs(level='ERROR'):
            for again in (self.back, self.restart):
                with self.subTest(again.__name__):
                    f = await self.start(solo=True)
                    f.tide_reveal(0)
                    with self.assertRaises(KeyError):
                        self.room.game.view(0)
                    self.drop()
                    await again()
                    self.assertIsNone(self.key())
                    self.assertEqual([[], []], self.field.unread)
                    await self.lives()

    async def test_saved_while_it_was_open(self):
        for bad in (self.bad_step, self.bad_page):
            with self.subTest(bad.__name__), bad(), self.assertLogs(level='ERROR'):
                f = await self.start(solo=True)
                f.tide_reveal(0)
                self.room.save()
                await self.restart()
                await self.lives()
                self.assertIsNone(self.key())
                await self.lives()
                self.assertEqual([[], []], saves.snapshot(self.room)['unread'])

    async def test_also_in_a_room_that_does_not_forgive(self):
        """There a mistake closes the room, and the save counts how often the talk came back."""
        self.app['forgiving'] = False
        f = await self.start(solo=True)
        f.tide_reveal(0)
        self.room.save()
        closed = 0
        with self.bad_step(), self.assertLogs(level='ERROR'):
            for _ in range(RETURNS+2):
                self.app['creates'].clear()
                await self.restart()
                closed += await self.run_for(lambda: not self.app['rooms'], 12)
                self.app['rooms'].setdefault(self.code, self.room)
        self.assertLessEqual(closed, RETURNS)
        self.assertIsNone(self.key())

    async def test_a_page_that_cannot_be_closed(self):
        f = await self.start()
        f.tide_reveal(0)
        with patch.object(Field, 'tide_dismiss', lambda *a: 1/0), self.assertLogs(level='ERROR'):
            self.press('dismiss', f.panel[0][1])
            self.assertEqual('tide_reveal', self.key())
            self.drop()
            await self.back()
        self.assertIsNone(self.key())

    async def test_it_comes_back_a_few_times_only(self):
        f = await self.start(solo=True)
        f.tide_reveal(0)
        for n in range(RETURNS):
            self.drop()
            if n % 2:
                await self.restart()  # the save knows the number
                self.app['creates'].clear()
            else:
                await self.back()
            self.assertEqual('tide_reveal', self.key())
        self.drop()
        await self.back()
        self.steps(1)
        self.assertIsNone(self.key())
        # Closing it starts the number anew.
        self.field.tide_reveal(0)
        self.drop()
        await self.back()
        self.assertEqual({'tide_reveal': 1}, self.field.returned[0])
        self.read()
        self.assertEqual({}, self.field.returned[0])

    async def test_a_page_the_story_opens_anew_starts_the_number_anew(self):
        """Also when the story closed the last one itself, without the reader."""
        f = await self.start(solo=True)
        f.tide_reveal(0)
        for _ in range(RETURNS-1):
            self.drop()
            await self.back()
        self.assertEqual([[('tide_reveal', TOWN, RETURNS-1)], []], self.field.unread_talks())
        self.field.stop(0)
        self.field.tide_reveal(0)
        self.assertEqual([[('tide_reveal', TOWN, 0)], []], self.field.unread_talks())
        for _ in range(2):
            self.drop()
            await self.back()
            self.assertEqual('tide_reveal', self.key())

    async def test_a_save_that_names_a_talk_the_story_has_not_reached(self):
        for key in registry.ONCE:
            with self.subTest(key):
                f = await self.start(solo=True)
                f.load_unread([[[key, region_id(f.players[0]['region']), 0]], []])
                self.steps(.2)
                self.room.game.view(0)
                self.assertNotEqual(ranch.RETURN, self.key())


class Registered(unittest.TestCase):
    """Every talk a story opens by itself is in `once` or `again` of its story."""
    HELP = ('%s opens the talk %r by itself, but its story does not say what happens when the '
            'connection breaks. Add it to `once` of the EPISODE, or to `again` with the reason when the '
            'player can hear the same words again (docs/episodes.md).')

    def missing(self, sources):
        found = story_talks.opened(sources, set(registry.TALK_OWNERS), set(registry.RESULTS))
        return {key: where for key, where in found.items()
                if key not in registry.ONCE and key not in registry.AGAIN}

    def test_all(self):
        self.assertEqual([], [self.HELP % (where, key) for key, where
                              in sorted(self.missing(story_talks.modules()).items())])

    def test_the_reader_finds_every_way(self):
        found = story_talks.opened(story_talks.modules(), set(registry.TALK_OWNERS), set(registry.RESULTS))
        for key in ('tide_opening', 'meadow_result', ranch.CALL, ranch.RETURN, lake.AFTERMATH, fog.ENDING,
                    school.HOME_TALK, valley.SEND, bay_data.RAINED, 'sprout_band', north_data.ENDING, north_data.SOUP):
            self.assertIn(key, found)

    def test_a_talk_that_is_not_registered_is_found(self):
        key = 'suicune'  # a talk nobody lists
        self.assertIn(key, registry.TALK_OWNERS)
        self.assertNotIn(key, {**registry.ONCE, **registry.AGAIN})
        for body in ('field.flags["a"] = 1\n    field.tide_open(i, KEY)',
                     'field.panel[i] = (KEY, field.ticket)',
                     'field.results[i]["tideStory"] = KEY',
                     'for one in (KEY,):\n        field.tide_open(i, one)',
                     'field.tell_team(i, KEY, free, field.tide_open)',
                     'later(field, i, KEY)',
                     'field.tide_open(i, KEY if field.solo else "tide_reveal")'):
            with self.subTest(body):
                code = ('def later(field, i, page):\n    field.tide_open(i, page)\n\n\n'
                        'def told(field, i):\n    %s\n' % body)
                source = story_talks.Source('stories/new.py', ast.parse(code), dict(KEY=key))
                self.assertIn(key, self.missing([source]))

    def test_a_mark_whose_value_is_no_talk(self):
        """results[seat][mark] = number: the hook of the mark opens its talk by name."""
        code = ('def after(field, i):\n    n = field.tries.get("road", 1)-1\n    field.results[i]["lost"] = n+1\n\n\n'
                'def lost(field, i, n):\n    %s\n\n\n'
                'EPISODE = Episode(name="new", results={"lost": lambda f, i, n: lost(f, i, n)})\n')
        for body, key in (('field.tell(i, LOST[n])', None), ('field.tide_open(i, KEY)', 'suicune')):
            source = story_talks.Source('stories/new.py', ast.parse(code % body), dict(KEY='suicune', LOST=[]))
            found = story_talks.opened([source], set(registry.TALK_OWNERS), {'lost'})
            self.assertEqual({key} - {None}, set(found), body)
        # A hook that opens the talk named by the mark: the value has to be a key that can be told.
        source = story_talks.Source('stories/new.py', ast.parse(code % 'field.tide_open(i, n)'), {})
        self.assertIn('road', story_talks.opened([source], {'road'}, {'lost'}))
        code = code.replace('field.tries.get("road", 1)-1', '3')
        with self.assertRaises(story_talks.Unclear):
            story_talks.opened([story_talks.Source('stories/new.py', ast.parse(code % 'field.tide_open(i, n)'), {})],
                               {'road'}, {'lost'})

    def test_a_key_that_cannot_be_told_is_no_silence(self):
        code = 'def told(field, i):\n    field.tide_open(i, field.pick())\n'
        with self.assertRaises(story_talks.Unclear):
            self.missing([story_talks.Source('stories/new.py', ast.parse(code), {})])

    def test_the_room_calls_it_twice(self):
        """On leaving before the page closes, and on coming back."""
        text = (story_talks.SERVER/'rooms/room.py').read_text(encoding='utf-8')
        self.assertEqual((1, 1), (text.count('.talk_left('), text.count('.talk_back(')))


if __name__ == '__main__':
    unittest.main()
