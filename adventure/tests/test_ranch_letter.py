"""The partner that carries Xiaodou's letter (stories/ranch_letter.py): chosen by both, really away
until the next morning, in the party, in battles and in saves.
"""
import unittest
from unittest import mock

from activities.life import HOUR
from battle.trials import Trial, active_slots
from creatures.field_data import FORMS
from reading import hold
from rooms import saves
from rooms.room import Room
from stories import eggs
from stories.chapter4 import SWARM
from stories.ranch_eggs import BIRD
from stories.ranch_life import EGGS, RANCH
from stories.ranch_letter import DAIRYMAID, KITE, KITE_KID, LETTER, REPLY
from test_eggs import EggCase
from world.places import SPOTS
from world.regions import Z, center


class Letter(EggCase):
    def setUp(self):
        super().setUp()
        eggs.TABLE.clear()
        eggs.TABLE.update({egg.id: egg for egg in EGGS})
        self.f.flags[KITE] = '1'
        self.hour(10)

    def hour(self, hour):
        """On to this hour, today or tomorrow."""
        life = self.f.life
        life.offset += (hour-life.hour(self.f.now)) % 24*HOUR
        self.calm(self.f, .2)

    def walk_up(self, key=KITE_KID, i=0):
        s = SPOTS[key]
        for n, seat in enumerate((i, 1-i)):
            self.f.players[seat].update(region=s['z'], pos=center(s['x']-n, s['y']+1))
        self.calm(self.f, .5)
        self.f.act(i, 'site', key)
        self.calm(self.f, .3)
        self.assertEqual(key, self.f.panel[i] and self.f.panel[i][0])
        return self.f.point_of(i)

    def close(self):
        for i in (0, 1):
            self.f.act(i, 'dismiss', None)
        self.calm(self.f, .2)

    def watch(self):
        """To the end of the scene: (states of the partner in the air, lines)."""
        air, said = [], []
        self.assertIsNotNone(self.f.egg_scene)
        for _ in range(1200):
            s = self.f.egg_scene
            if not s:
                self.clear(self.f)
                return air, said
            air.append(self.f.egg_picture(s)['cast']['partner'].get('air', 0))
            said += [w['text'] for w in s['says'] if w.get('text') and w['text'] not in said]
            self.calm(self.f, .05)
        self.fail('The scene does not end')

    def send(self):
        self.walk_up()
        hold(self.f, 'bird')
        return self.watch()

    def names(self, i=0):
        return [self.f.books[i][n]['form'] for n in self.f.party[i]]

    def test_it_flies_up_and_does_not_come_down_again(self):
        self.give('pidgeot')
        air, said = self.send()
        self.assertTrue(any('看不见了' in line for line in said))
        self.assertEqual(air, sorted(air))  # up, and never down
        self.assertEqual(1, air[-1])

    def test_the_two_decide_together_and_the_boat_stays_possible(self):
        self.give('pidgeot', seat=1)
        point = self.walk_up()
        self.assertEqual({'bird', 'fly', 'mail'}, {cmd for cmd, _ in point['buttons']})
        self.f.act(0, 'resolve', [point['ticket'], 'bird'])  # one alone cannot send the friend's
        self.calm(self.f, .5)
        self.assertIsNone(self.f.egg_scene)
        self.assertEqual('pidgeot', self.f.players[1]['lead'])
        self.assertNotIn(LETTER, self.f.flags)
        hold(self.f, 'mail')
        self.assertTrue(self.f.flags[LETTER].startswith('mail:'))
        self.assertEqual('pidgeot', self.f.players[1]['lead'])

    def test_it_is_really_away_until_the_morning(self):
        n = self.give('pidgeot')
        self.send()
        f, book = self.f, len(self.f.books[0])
        for op in (['lead', n], ['in', n], ['auto'], ['replace', n, f.party[0][0]], ['release', [n]]):
            f.manage(0, op)
            self.assertNotIn(n, f.party[0], op)
        f.act(0, 'lead', n)
        self.assertNotIn(n, f.party[0])
        self.assertNotIn(n, active_slots(f, 0))
        self.assertNotIn(n, f.suggested(0, 'wind'))
        self.assertFalse(f.books[0][n].get('released'))
        self.assertTrue(f.party[0])
        self.assertEqual(book, len(f.books[0]))
        self.hour(5)
        self.assertNotIn(n, f.party[0])
        self.assertIn('认得路', self.walk_up()['text'])  # no answer before the sun is up
        self.assertNotIn(REPLY, f.flags)
        self.close()
        self.hour(6.2)
        self.assertEqual('pidgeot', next(s for s in f.locations(RANCH) if s['id'] == KITE_KID)['bird'])
        self.assertIn('窖门口', self.walk_up(DAIRYMAID)['text'])
        self.close()
        self.assertIn('左边袖子', self.walk_up()['text'])
        self.assertNotIn(n, f.party[0])  # asleep while Bean tells
        self.close()
        self.assertIn(n, f.party[0])
        self.assertIn('回到了队伍', str(f.log[0]))
        f.manage(0, ['lead', n])
        self.assertEqual('pidgeot', f.players[0]['lead'])

    def test_it_comes_back_although_nobody_visits(self):
        n = self.give('pidgeot')
        self.send()
        self.hour(9)
        self.assertNotIn(n, self.f.party[0])
        self.hour(12.1)
        self.assertIn(n, self.f.party[0])
        # The words no longer show somebody asleep who is not there.
        self.assertNotIn('窖门口那只', self.walk_up(DAIRYMAID)['text'])
        self.close()
        self.assertNotIn('累得睡着', self.walk_up()['text'])

    def test_a_save_in_between(self):
        n = self.give('pidgeot')
        self.send()
        saves.checkpoint(self.room)
        room = Room()
        room.path = self.room.path
        self.assertTrue(saves.restore(room, 'b'))
        self.room, self.f = room, room.game.field
        self.assertNotIn(n, self.f.party[0])
        self.assertTrue(self.f.party[0])
        self.clear(self.f)
        self.hour(6.2)
        self.assertNotIn(n, self.f.party[0])
        self.hour(12.1)
        self.assertIn(n, self.f.party[0])

    def test_nobody_is_left_without_a_partner(self):
        n = self.give('pidgeot')
        self.f.party[0][:] = [n]
        self.f.manage(0, ['lead', n])
        point = self.walk_up()
        self.assertEqual({'fly', 'mail'}, {cmd for cmd, _ in point['buttons']})
        self.assertIn('没人陪你', point['text'])

    def test_not_at_night_and_not_in_a_thunderstorm(self):
        self.give('pidgeot')
        self.hour(23)
        self.assertNotIn('bird', dict(self.walk_up()['buttons']))
        self.close()
        self.hour(10)
        self.f.sky = '雷雨'
        s = SPOTS[KITE_KID]
        self.f.players[0].update(region=RANCH, pos=center(s['x'], s['y']+1))
        self.f.inspect(0, KITE_KID)
        self.assertNotIn('bird', dict(self.f.actions(0)['buttons']))

    def test_the_next_letter_can_still_fly(self):
        self.give('pidgeot')
        self.f.flags[LETTER] = 'mail:%d' % self.f.egg_morning()
        self.assertEqual([], self.walk_up()['buttons'])
        self.close()
        self.hour(9)
        self.assertEqual([], self.walk_up()['buttons'])  # first the answer
        self.close()
        self.assertEqual({'bird', 'later'}, {cmd for cmd, _ in self.walk_up()['buttons']})
        hold(self.f, 'later')
        self.assertTrue(self.f.flags[LETTER].startswith('mail:'))
        self.walk_up()
        hold(self.f, 'bird')
        self.watch()
        self.assertTrue(self.f.flags[LETTER].startswith('bird:'))
        self.assertNotIn(REPLY, self.f.flags)
        self.assertEqual([], self.walk_up()['buttons'])

    def test_answers_wait_for_the_sun(self):
        for way in ('fly', 'mail'):
            self.f.flags.pop(REPLY, None)
            self.hour(22)
            self.f.flags[LETTER] = f'{way}:{self.f.egg_morning()}'
            self.hour(.5)
            self.walk_up()
            self.assertNotIn(REPLY, self.f.flags)
            self.close()
            self.hour(6.5)
            self.walk_up()
            self.assertIn(REPLY, self.f.flags)
            self.close()

    def test_the_dairy_does_not_tell_of_a_night_that_was_not(self):
        self.walk_up()
        hold(self.f, 'mail')
        self.close()
        self.close()
        self.assertNotIn('三回天', self.walk_up(DAIRYMAID)['text'])

    def test_walking_away_before_it_is_up_keeps_it_here(self):
        n = self.give('pidgeot')
        self.walk_up()
        hold(self.f, 'bird')
        self.f.players[0]['pos'] = center(10, 25)
        self.calm(self.f, 5)
        self.assertIsNone(self.f.egg_scene)
        self.assertIn(n, self.f.party[0])
        self.assertNotIn(LETTER, self.f.flags)

    def until_up(self):
        """The last moment before it counts."""
        for _ in range(1200):
            s = self.f.egg_scene
            if s['cast']['partner']['air'] < 0:
                return
            self.calm(self.f, .05)
        self.fail('It never flies up')

    def test_the_others_go_into_the_box_before_it_is_up(self):
        """Trainers may sort their team while the scene plays: the room must not stop, and nobody is
        left alone."""
        for op in ('box', 'release'):
            with self.subTest(op):
                self.setUp()
                f, n = self.f, self.give('pidgeot')
                other = 0
                if op == 'release':
                    other = self.give('squirtle', lead=False)
                    f.manage(0, ['box', 0])
                self.walk_up()
                hold(f, 'bird')
                self.calm(f, 1)
                f.act(0, 'team', ['box', other, f.party[0].copy()] if op == 'box' else
                      ['release', [other], f.party[0].copy()])
                self.assertEqual([n], f.party[0])
                _, said = self.watch()
                self.assertEqual([n], f.party[0])
                self.assertEqual(n, f.players[0]['slot'])
                self.assertNotIn(LETTER, f.flags)
                self.assertFalse(f.away(0))
                self.assertFalse(f.egg_seen(BIRD))
                self.assertIn('不放心', f.notices[0][1])
                self.assertFalse(any('看不见了' in line for line in said))
                f.view(0)
                saves.checkpoint(self.room)
                if op == 'box':  # with somebody else along, it can be asked again
                    f.manage(0, ['in', 0])
                    self.send()
                    self.assertTrue(f.flags[LETTER].startswith('bird:'))

    def test_the_friend_reads_words_of_their_own_when_it_turns_back(self):
        f = self.f
        self.give('pidgeot')
        self.walk_up()
        hold(f, 'bird')
        self.calm(f, 1)
        f.act(0, 'team', ['box', 0, f.party[0].copy()])
        self.watch()
        self.assertIn('不放心留你一个人', f.notices[0][1])
        self.assertIn('不放心丢下甲', f.notices[1][1])

    def test_another_partner_comes_to_the_front_before_it_is_up(self):
        for op in ('lead', 'swap', 'replace', 'walk'):
            with self.subTest(op):
                self.setUp()
                f, n = self.f, self.give('pidgeot')
                if op == 'replace':
                    self.give('squirtle', lead=False)
                    f.manage(0, ['box', 0])
                self.walk_up()
                hold(f, 'bird')
                self.calm(f, 1)
                self.assertIsNotNone(f.egg_scene)
                if op == 'walk':
                    f.players[0]['pos'] = center(10, 25)
                else:
                    f.act(0, 'team', dict(lead=['lead', 0], swap=['swap', n, 0],
                                          replace=['replace', 0, n])[op]+[f.party[0].copy()])
                self.watch()
                self.assertNotIn(LETTER, f.flags)
                self.assertIn('还在小豆手里', f.notices[0][1])
                self.assertEqual(op != 'walk', '走在最前面' in f.notices[0][1])

    def test_whoever_stays_with_the_child_hears_that_it_did_not_go(self):
        for how in ('leaves', 'offline'):
            with self.subTest(how):
                self.setUp()
                f = self.f
                self.give('pidgeot')
                self.walk_up()
                hold(f, 'bird')
                self.calm(f, 1)
                self.assertEqual((0, 0), (f.egg_scene['seat'], f.egg_scene['by']))
                f.notices[1] = None
                if how == 'leaves':
                    f.players[0].update(region=SPOTS['bay']['z'], pos=[300, 300])
                else:
                    f.offline[0] = True
                self.watch()
                self.assertNotIn(LETTER, f.flags)
                self.assertIn('还在小豆手里', f.notices[1][1])

    def test_an_offline_friend_does_not_keep_the_host_from_the_volunteer_battle(self):
        f = self.f
        f.books[1][0].update(form='charizard')
        f.sync_lead(1)
        self.give('charmander', seat=1, lead=False)
        self.send()
        self.assertIn(0, f.away(1))
        for i in (0, 1):
            f.ch4['hold'][i].update(state='chasing', until=f.now+9999, marks=list(f.ch4_marks(i)))
        self.assertFalse(f.ch4_team_ok(0, SWARM, 1))
        f.offline[1] = True
        self.assertTrue(f.ch4_team_ok(0, SWARM, 1))
        trial = Trial(f, 0, SPOTS[SWARM], True)
        self.assertEqual([0], trial.slots[0])
        self.assertNotIn(0, trial.slots[1])  # it is still on its way over the sea

    def test_a_thunderstorm_comes_before_it_is_up(self):
        n = self.give('pidgeot')
        self.walk_up()
        hold(self.f, 'bird')
        self.until_up()
        with mock.patch.object(type(self.f), 'start_weather', lambda f: setattr(f, 'sky', '雷雨')):
            self.watch()
        self.assertIn(n, self.f.party[0])
        self.assertNotIn(LETTER, self.f.flags)

    def test_an_empty_team_never_stops_the_room(self):
        self.f.party[0][:] = []
        self.f.sync_lead(0)
        self.assertEqual([0], self.f.party[0])

    def test_the_team_screen_says_where_it_is(self):
        f, n = self.f, self.give('pidgeot')
        self.send()
        def told():
            f.manage(0, ['in', n])
            self.assertIn(f.release_view(0)['locked'][str(n)], f.notices[0][1])
            return f.notices[0][1]
        self.assertIn('明天早上才回来', told())
        self.hour(3)
        self.assertIn('天一亮就回来', told())
        self.hour(8)
        self.assertEqual('pidgeot', f.letter_sleeper())
        self.assertIn('窖门口睡觉', told())
        self.assertNotIn('外面', told())

    def test_the_starter_does_not_fight_while_it_is_away(self):
        """The volunteer battle of chapter four takes the starters only."""
        f = self.f
        f.books[0][0].update(form='charizard')
        f.sync_lead(0)
        self.give('squirtle', lead=False)
        for i in (0, 1):
            f.ch4['hold'][i].update(state='chasing', until=f.now+9999, marks=list(f.ch4_marks(i)))
        self.assertTrue(f.ch4_team_ok(1, SWARM, 0))
        self.send()
        self.assertIn(0, f.away(0))
        f.request(0, SWARM, True)
        self.assertIsNone(f.invite)
        self.assertIsNone(f.fights[0])
        self.assertIn('送信', f.notices[0][1])
        f.request(1, SWARM, True)
        self.assertIsNone(f.invite)
        self.assertIn('初始伙伴', f.notices[1][1])
        self.hour(8)
        self.hour(12.1)
        self.assertTrue(f.ch4_team_ok(0, SWARM, 1))

    def test_thunder_at_noon_is_not_the_night(self):
        self.give('pidgeot')
        s = SPOTS[KITE_KID]
        self.f.players[0].update(region=RANCH, pos=center(s['x'], s['y']+1))
        self.f.sky = '雷雨'
        self.f.inspect(0, KITE_KID)
        text = self.f.actions(0)['text']
        self.assertIn('打雷', text)
        self.assertNotIn('天亮', text)
        self.close()
        self.f.sky = '晴'
        self.hour(23)
        text = self.walk_up()['text']
        self.assertIn('天亮', text)
        self.assertNotIn('雷', text)

    def test_a_partner_with_a_name_everybody_knows(self):
        self.give('charizard')
        self.assertIn(FORMS['charizard'], self.walk_up()['text'])

    def test_back_on_the_ranch_the_bird_and_the_blanket_do_not_speak_at_once(self):
        """Only the last message is sent; the first stays long enough to be read, and no longer."""
        f = self.f
        self.give('pidgeot')
        self.send()
        for i in (0, 1):
            f.players[i].update(region=Z('tide_town'), pos=center(30, 20+i))
        self.hour(9)
        self.calm(f, 7)
        f.flags['farm_carry'] = 'ewe:0'
        for i in (0, 1):
            f.players[i].update(region=RANCH, pos=center(23, 30+i))
        f.life.offset += (13-f.life.hour(f.now)) % 24*HOUR
        heard = []
        for _ in range(200):
            f.panel[:] = [None, None]
            f.tick(.05)
            if f.notices[0] and f.notices[0] not in [h[:3] for h in heard]:
                heard.append(list(f.notices[0]))
        texts = [str(h[1]) for h in heard]
        bird = next(n for n, text in enumerate(texts) if '睡醒了' in text)
        blanket = next(n for n, text in enumerate(texts) if '毯子抱好了' in text)
        self.assertLess(bird, blanket)
        gap = heard[blanket][0]-heard[bird][0]
        self.assertGreater(gap, 2.4)
        self.assertLess(gap, 3)


if __name__ == '__main__':
    unittest.main()
