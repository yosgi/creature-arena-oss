"""Names on the battle screen: whose creature fights on which side."""
import json
import subprocess
import unittest
from pathlib import Path
from types import SimpleNamespace as Fight

from battle import trainers
from battle.encounter import Encounter
from battle.trainers import rival_name
from creatures.field_data import FORMS
from i18n import Name
from i18n.catalog import translate
from stories import registry  # noqa: F401  (adds the places of the chapters)
from world.places import GYM_STAFF, SPOTS

HAND = Path(__file__).parents[1]/'web/shared-hand.js'


def people(*names):
    return [dict(name=Name(name)) for name in names]


def names(fight, players):
    return {side: t['name'] for side, t in trainers.trainers(fight, players).items()}


class WhomOneFights(unittest.TestCase):
    def test_no_battle_is_against_a_place(self):
        """The guards of the nets and cages had the name of what they guarded, in the battle and on its result."""
        got = {key: rival_name(site) for key, site in SPOTS.items() if site['kind'] in ('boss', 'gym_staff', 'elite', 'legend')}
        self.assertEqual({'黑衣人'}, {got[k] for k in ('lake_net', 'bay_west', 'bay_mast')})
        self.assertEqual('黑衣人头目', got['bay_east'])
        self.assertEqual([FORMS['ninetales'], FORMS['lanternshade'], FORMS['raikou']],
                         [got[k] for k in ('village', 'clocktower', 'raikou')])
        for key, name in got.items():
            self.assertNotRegex(name, '渔网|铁笼|木桶|缠住|村庄|停摆|影子|足迹|光点', key)


class TrainerNames(unittest.TestCase):
    def test_each_side_has_its_player(self):
        coop = Fight(sides=('a1', 'a2'), seats=[1, 0], foes={})
        out = trainers.trainers(coop, people('Mia', '小鑫'))
        self.assertEqual({'a1': dict(name='小鑫', player=1), 'a2': dict(name='Mia', player=0)}, out)
        duel = Fight(sides=('player', 'opponent'), seats=[0, 1], foes={})
        self.assertEqual({'player': 'Mia', 'opponent': '小鑫'}, names(duel, people('Mia', '小鑫')))

    def test_wild_battle_names_the_helper_only_after_joining(self):
        wild = Fight(sides=Encounter.sides, seats=[1], foes=Encounter.foes)
        self.assertEqual({'player': 'Leo'}, names(wild, people('Mia', 'Leo')))
        wild.seats.append(0)
        self.assertEqual({'player': 'Leo', 'a2': 'Mia'}, names(wild, people('Mia', 'Leo')))

    def test_equal_or_missing_names_are_told_apart(self):
        self.assertEqual(['小明 1P', '小明 2P'], trainers.player_names(people('小明', '小明')))
        self.assertEqual(['mia 1P', 'MIA 2P'], trainers.player_names(people('mia', 'MIA')))
        self.assertEqual(['1P', '2P'], trainers.player_names(people('', ' ')))
        self.assertEqual(['1P', '2P'], trainers.player_names([{}, {}]))

    def test_names_are_one_short_line_and_never_translated(self):
        odd = trainers.player_names(people('a\nb\u202ec\x00d', 'x'*90))
        self.assertEqual(['abcd', 'x'*trainers.LONGEST], odd)
        self.assertTrue(all(isinstance(n, Name) for n in odd+trainers.player_names(people('图鉴', '图鉴'))))
        self.assertEqual({'name': '图鉴'}, translate({'name': trainers.player_names(people('图鉴', 'b'))[0]}, 'en'))

    def test_opponents_with_a_person_behind_them(self):
        self.assertEqual(['阿穗', '阿麦'], trainers.opponents(SPOTS['maple']))
        self.assertEqual(['海音'], trainers.opponents(SPOTS['tide']))
        student = next(iter(GYM_STAFF.values()))
        self.assertEqual([student['name']], trainers.opponents(student))
        for wild in ('bay', 'road', 'elite9', 'raikou', 'lake_net'):
            self.assertEqual([], trainers.opponents(SPOTS[wild]), wild)


class SharedScreen(unittest.TestCase):
    """The page side: one mark per person on every screen, and energy that never looks full early."""
    def run_node(self, body):
        script = 'const m=await import(%s);console.log(JSON.stringify(%s))' % (json.dumps(HAND.resolve().as_uri()), body)
        out = subprocess.run(['node', '--input-type=module', '-e', script], capture_output=True, text=True, timeout=30)
        self.assertEqual(0, out.returncode, out.stderr)
        return json.loads(out.stdout)

    def test_marks(self):
        t = json.dumps(dict(a1=dict(name='Mia', player=0), a2=dict(name='Leo', player=1), b1=dict(name='海音')))
        marks = lambda me, seat: self.run_node('Object.values(m.trainerMarks(%s,%d,%d)).map(t=>t.mark)' % (t, me, seat))
        self.assertEqual([1, 2, 0], marks(0, 1))
        self.assertEqual([1, 2, 0], marks(1, 2))
        self.assertEqual([1, 2, 0], marks(0, 0))
        self.assertEqual([2, 1, 0], marks(1, 0))
        self.assertEqual({}, self.run_node('m.trainerMarks(undefined,0,1)'))

    def test_energy_fills_ball_after_ball(self):
        self.assertEqual([0, 0], self.run_node('m.orbLevels(0,0,2)'))
        self.assertEqual([.45, 0], self.run_node('m.orbLevels(0,.5,2)'))
        self.assertEqual([1, 0], self.run_node('m.orbLevels(1,0,2)'))
        self.assertEqual([1, .225], self.run_node('m.orbLevels(1,.25,2)'))
        self.assertEqual([1, 1], self.run_node('m.orbLevels(3,.7,2)'))
        self.assertLess(self.run_node('m.orbLevels(0,.999,1)')[0], .95)

    def test_waiting_for_energy_differs_from_being_blocked(self):
        state = lambda *rows, playable=True: self.run_node('m.cardState(%s,%s)' % (
            json.dumps([dict(ok=ok, reason=reason) for ok, reason in rows]), json.dumps(playable)))
        self.assertEqual('ready', state((False, 'no_bench'), (True, '')))
        self.assertEqual('wait', state((True, ''), playable=False))
        self.assertEqual('charging', state((False, 'insufficient_pokeballs')))
        self.assertEqual('blocked', state((False, 'partner_cooldown')))
        self.assertEqual('blocked', state())


if __name__ == '__main__':
    unittest.main()
