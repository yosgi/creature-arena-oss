"""Long talks (told_long and what follows it in field/dialogue.py): each trainer is told all of it until
its last page was on their own screen and they closed it.
"""
import json
import shutil
import subprocess
import unittest
from pathlib import Path
from unittest.mock import patch

from rooms import saves
from rooms.session import Adventure
from stories import registry
from stories.episode import Once
from test_unread_talks import RANCH, Talks

NAME = 'some_story'
WEB = Path(__file__).resolve().parents[1]/'web'


class LongTalks(unittest.TestCase):
    def setUp(self):
        game = Adventure()
        game.open_picker()
        for i in (0, 1):
            game.choose(i, [i])
        self.f = game.field
        self.f.panel[1] = None
        self.f.panel[0] = ('some_place', 7)
        self.f.players[1]['region'] = RANCH  # not beside, unless a test says so

    def told(self, i, ticket=7, name=NAME, *same):
        return self.f.told_long(i, name, ticket, *same)

    def test_only_the_last_page_counts_and_only_for_its_reader(self):
        f = self.f
        self.assertTrue(self.told(0))
        for wrong in (None, [], 'x', True, 6, 10**9):
            f.act(0, 'heard', wrong)
        f.act(1, 'heard', 7)  # has nothing open
        self.assertTrue(self.told(0, 8) and self.told(1, 9))
        f.act(0, 'heard', 7)
        self.assertTrue(self.told(0))  # the open page keeps its words
        self.assertFalse(f.heard_long(0, NAME))
        f.panel[0] = None
        self.assertFalse(self.told(0, 10))
        self.assertTrue(self.told(1, 11))
        self.assertTrue(f.heard_long(0, NAME))
        f.tick_dialogue()
        self.assertEqual('1', f.seen[0]['told:'+NAME])
        self.assertNotIn('told:'+NAME, f.seen[1])

    def test_the_next_page_of_the_same_moment_knows_it(self):
        """A button that opens the talk again with other words."""
        f = self.f
        self.told(0)
        f.act(0, 'heard', 7)
        f.panel[0] = ('some_place', 8)
        self.assertFalse(self.told(0, 8))

    def listens(self):
        f = self.f
        f.listen[1], f.mirror[1], f.panel[1] = 0, f.panel[0], f.panel[0]

    def test_only_who_reports_the_last_page_has_heard_it(self):
        """On two machines one of them reads faster; on one screen each half reports its own page."""
        for reports in ((0,), (1,), (0, 1)):
            self.setUp()
            f = self.f
            self.listens()
            self.told(0)
            for i in reports:
                f.act(i, 'heard', 7)
            f.panel[:] = [None, None]
            f.listen[1] = None
            self.assertEqual([i in reports for i in (0, 1)], [f.heard_long(i, NAME) for i in (0, 1)])

    def test_who_reads_the_end_alone_hears_it_alone(self):
        f = self.f
        self.listens()
        self.told(0)
        f.panel[0], f.leftover[1] = None, dict(ticket=7)
        f.act(1, 'heard', 7)
        f.listen[1] = f.panel[1] = None
        self.assertTrue(self.told(0, 8))
        self.assertFalse(self.told(1, 9))

    def test_a_friend_who_listens_and_has_not_heard_it_gets_all_of_it(self):
        self.f.seen[0]['told:'+NAME] = '1'
        self.listens()
        self.assertTrue(self.told(0))

    def test_a_friend_who_joins_later_does_not_change_the_words(self):
        f = self.f
        f.seen[0]['told:'+NAME] = '1'
        with patch.object(f, 'can_listen', lambda j, i: False):
            self.assertFalse(self.told(0))
        self.listens()
        self.assertFalse(self.told(0))
        self.assertTrue(self.told(1, 8))  # asking for it, they hear all of it

    def test_what_somebody_missed_is_told_in_another_talk(self):
        """The same name in two panels: hearing it in one of them is enough."""
        f = self.f
        f.panel[1] = ('another_place', 8)
        self.assertTrue(self.told(0) and self.told(1, 8))
        f.act(1, 'heard', 8)
        f.panel[1] = None
        self.assertFalse(self.told(1, 9))
        self.assertTrue(self.told(0))

    def test_several_in_one_panel_and_talks_that_say_the_same(self):
        f = self.f
        self.assertTrue(self.told(0))
        f.seen[0]['told:known'] = '1'
        self.assertFalse(self.told(0, 7, 'known'))  # another one in full does not make it long
        self.assertFalse(self.told(0, 7, 'other', 'known'))
        self.assertTrue(self.told(0, 7, 'third'))
        self.assertTrue(f.tells_long(7) and not f.tells_long(8))
        f.act(0, 'heard', 7)
        f.panel[0] = None
        self.assertTrue(f.heard_long(0, NAME) and f.heard_long(0, 'third'))
        self.assertFalse(f.heard_long(0, 'other'))

    def test_an_open_page_keeps_its_words_whatever_the_friend_opens(self):
        self.told(0)
        self.f.seen[0]['told:'+NAME] = '1'
        for ticket in range(20, 60):
            self.told(1, ticket)
        self.assertTrue(self.told(0))
        self.assertLess(len(self.f.wording), 12)

    def test_the_report_is_no_sign_of_a_hand_on_the_controller(self):
        f = self.f
        f.now, before = f.now+50, f.pressed_at[0]
        f.act(0, 'heard', 7)
        self.assertEqual(before, f.pressed_at[0])


KEY = 'tide_reveal'  # said only once, and told in full here
ELSEWHERE = 'dragon_print'  # another place that tells KEY to whoever has missed it


class LostConnections(Talks):
    """Together with the talks said only once (test_unread_talks.py)."""

    async def start(self, solo=False):
        """The words of KEY become a long talk. A second key can always be asked for again."""
        from field.wild import Field
        old = Field.tide_point

        def point(f, i, key, ticket):
            with patch.object(Field, 'told_long', lambda *names: False):  # only the words below count here
                page = old(f, i, key, ticket)
            if key in (KEY, 'tide_quest', ELSEWHERE):
                name = KEY if key == ELSEWHERE else key
                page['text'] = '旁白：很长。\n旁白：真的很长。' if f.told_long(i, name, ticket) else '旁白：短。'
                if key == ELSEWHERE:
                    page['text'] += '\n旁白：这里是另一处。'
            return page
        change = patch.object(Field, 'tide_point', point)
        change.start()
        self.addCleanup(change.stop)
        f = await super().start(solo)
        f.players[1]['region'] = RANCH  # not beside, unless a test says so
        f.by_hand = True  # the trainers ask for the words again and again
        return f

    def long(self, i=0):
        return bool(self.field.point_of(i).get('long'))

    def end(self, i=0):
        self.press('heard', self.field.point_of(i)['ticket'], i)

    def knows(self, i=0, key=KEY):
        return self.field.heard_long(i, key)

    async def test_it_comes_back_in_full_until_it_was_closed_after_its_end(self):
        for solo in (True, False):
            f = await self.start(solo)
            f.tide_open(0, KEY)
            for at_the_end in (False, True, True):
                self.assertTrue(self.long())
                if at_the_end:
                    self.end()
                self.drop()
                self.assertFalse(self.knows())
                await self.back()
                self.assertEqual(KEY, self.key())
            self.assertTrue(self.long())
            self.end()
            self.read()
            self.assertTrue(self.knows())
            self.drop()
            await self.back()
            self.steps(1)
            self.assertIsNone(self.key())
            self.assertEqual([[], []], f.unread)
            # The friend has not heard it, and who comes back is brought beside them.
            f.players[1]['region'] = RANCH if f.players[0]['region'] != RANCH else RANCH+1
            f.tide_open(0, KEY)
            self.assertFalse(self.long())

    async def test_closed_half_way_it_does_not_come_back_but_is_not_heard(self):
        f = await self.start()
        f.tide_open(0, KEY)
        self.press('dismiss', f.panel[0][1])
        self.drop()
        await self.back()
        self.steps(1)
        self.assertIsNone(self.key())
        f.tide_open(0, KEY)
        self.assertTrue(self.long())

    async def test_one_that_does_not_come_back_by_itself(self):
        f = await self.start()
        f.tide_open(0, 'tide_quest')
        f.point_of(0)
        self.end()
        self.drop()
        await self.back()
        self.assertIsNone(self.key())
        f.tide_open(0, 'tide_quest')
        self.assertTrue(self.long())

    async def test_a_restart_of_the_server_at_the_last_page(self):
        f = await self.start(solo=True)
        f.tide_open(0, KEY)
        self.assertTrue(self.long())
        self.end()
        self.room.save()
        await self.restart()
        self.assertEqual(KEY, self.key())
        self.assertTrue(self.long())
        self.end()
        self.read()
        self.room.save()
        await self.restart()
        self.steps(1)
        self.assertIsNone(self.key())
        self.assertTrue(self.knows())

    async def test_a_friend_who_drops_out_while_the_other_reads_the_end(self):
        f = await self.start()
        f.players[1].update(region=f.players[0]['region'])
        f.tide_open(0, KEY)
        self.steps(.2)
        self.assertEqual(0, f.listen[1])
        self.assertTrue(self.long(0) and self.long(1))
        self.end(0)
        self.drop(1)
        self.read(0)
        self.steps(.2)
        self.assertTrue(self.knows(0))
        self.assertFalse(self.knows(1))
        await self.back(1)
        self.assertEqual(KEY, self.key(1))
        self.assertTrue(self.long(1))
        self.end(1)
        self.read(1)
        self.assertTrue(self.knows(1))

    async def beside(self, *heard):
        f = await self.start()
        f.players[1].update(region=f.players[0]['region'])
        for i in heard:
            f.seen[i]['told:'+KEY] = '1'
        f.tide_open(0, KEY)
        self.steps(.2)
        self.assertEqual(0, f.listen[1])
        return f

    async def test_two_read_it_and_one_answers(self):
        f = await self.beside()
        self.assertTrue(self.long(1))
        self.end(1)
        self.read(1)  # the answer of the listener closes both, but the other had not read the end
        self.steps(.2)
        self.assertEqual([None, None], f.panel)
        self.assertEqual([False, True], [self.knows(0), self.knows(1)])

    async def test_the_friend_beside_makes_it_long_at_once(self):
        """Not first two lines and then six when the friend begins to listen."""
        f = await self.beside(0)
        self.assertTrue(self.long(0) and self.long(1))
        self.press('dismiss', f.panel[0][1], 0)
        self.press('dismiss', f.panel[1][1], 1)
        # Once the friend has walked out of it, the one who knows it is not told it again and again.
        f.tide_open(0, KEY)
        self.steps(.2)
        self.assertFalse(self.long(0))

    async def test_each_had_it_open_alone_and_one_did_not_finish(self):
        """Later the one who knows it is told the short words, since the friend beside does not listen."""
        for reads in (0, 1):
            for first in (0, 1):
                with self.subTest(reads=reads, first=first):
                    f = await self.start()
                    f.players[1].update(region=f.players[0]['region'])
                    f.tide_open(first, KEY)
                    f.tide_open(1-first, KEY)
                    self.steps(.2)
                    self.assertEqual([None, None], f.listen)
                    self.assertTrue(self.long(0) and self.long(1))
                    self.press('dismiss', f.panel[1-reads][1], 1-reads)
                    self.end(reads)
                    self.read(reads)
                    self.steps(.2)
                    self.assertEqual([None, None], f.panel)
                    f.tide_open(reads, KEY)
                    self.steps(.2)
                    self.assertFalse(self.long(reads))
                    self.press('dismiss', f.panel[reads][1], reads)
                    self.steps(.2)
                    f.tide_open(1-reads, KEY)
                    self.assertTrue(self.long(1-reads))  # who did not finish it still gets all of it

    async def told_elsewhere(self, reads):
        """Seat 0 speaks and seat 1 listens; only `reads` gets to the end. Then `reads` opens the other
        place with the friend beside."""
        f = await self.beside()
        missed = 1-reads
        self.assertTrue(self.long(0) and self.long(1))
        self.end(reads)
        self.press('dismiss', f.panel[missed][1], missed)
        self.press('dismiss', f.panel[reads][1], reads)
        self.steps(.2)
        self.assertEqual([None, None], f.panel)
        self.assertEqual([reads == 0, reads == 1], [self.knows(0), self.knows(1)])
        f.tide_open(reads, KEY)  # the same place stays short
        self.steps(.2)
        self.assertFalse(self.long(reads))
        for i in (0, 1):
            if f.panel[i]:
                self.press('dismiss', f.panel[i][1], i)
        self.steps(.2)
        f.tide_open(reads, ELSEWHERE)
        self.steps(.2)
        self.assertEqual(reads, f.listen[missed])
        self.assertTrue(self.long(reads) and self.long(missed))
        self.end(missed)
        self.press('dismiss', f.panel[missed][1], missed)
        self.press('dismiss', f.panel[reads][1], reads)
        self.steps(.2)
        self.assertTrue(self.knows(missed))
        f.tide_open(reads, ELSEWHERE)
        self.steps(.2)
        self.assertFalse(self.long(reads))

    async def test_another_place_tells_it_to_a_speaker_who_did_not_finish(self):
        await self.told_elsewhere(1)

    async def test_another_place_tells_it_to_a_listener_who_did_not_finish(self):
        await self.told_elsewhere(0)

    async def test_a_friend_who_comes_while_the_short_words_are_read(self):
        f = await self.start()
        f.players[1].update(region=RANCH)
        f.seen[0]['told:'+KEY] = '1'
        f.tide_open(0, KEY)
        rows = f.point_of(0)['dialogue']
        self.steps(.2)
        f.players[1].update(region=f.players[0]['region'])
        self.steps(.5)
        self.assertEqual(rows, f.point_of(0)['dialogue'])
        self.assertFalse(self.long(0))
        f.panel[:] = [None, None]
        f.tide_open(1, KEY)
        self.assertTrue(self.long(1))

    async def test_the_room_goes_back_a_moment(self):
        f = await self.start()
        f.tide_open(0, KEY)
        self.assertTrue(self.long())
        self.room.rewind.take()
        self.end()
        self.read()
        self.assertTrue(self.room.rewind.back())
        self.steps(1)
        self.assertIsNot(f, self.field)
        self.assertTrue(self.knows())
        self.assertIsNone(self.key())

    async def test_first_of_once_can_ask_for_the_long_words(self):
        f = await self.start()
        once = Once(first=lambda f, i, ticket: f.tells_long(ticket))
        with patch.dict(registry.ONCE, {KEY: once}):
            f.tide_open(0, KEY)
            f.point_of(0)
            self.drop()
            await self.back()
            self.assertEqual(KEY, self.key())
            self.end()
            self.read()
            f.tide_open(0, KEY)
            f.point_of(0)
            self.drop()
            await self.back()
            self.steps(1)
            self.assertIsNone(self.key())

    async def test_old_saves(self):
        """What a save from before knows is asked once, for each trainer; a new save says it itself."""
        f = await self.start()
        f.seen[0]['told:kept'] = '1'
        old = saves.snapshot(self.room)
        old.pop('longTalks')
        rules = {'one': lambda f, i: i == 0, 'none': lambda f, i: False, 'fails': lambda f, i: 1/0}

        def heard():
            return [sorted(k for k in row if k.startswith('told:')) for row in self.field.seen]
        with patch.dict(registry.TOLD, rules, clear=True):
            for bad in (None, 5, 'one', {'one': 1}, [['one']]):
                for row in f.seen:
                    row.pop('told:one', None)
                with self.assertLogs(level='ERROR'):
                    f.load_long(bad)
                self.assertEqual([['told:kept', 'told:one'], []], heard(), bad)
            f.seen[0].pop('told:one')
            self.assertEqual(['fails', 'none', 'one'], saves.snapshot(self.room)['longTalks'])
            self.room.save()
            await self.restart()
            self.assertIsNot(f, self.field)
            # Saved with this talk: not asked again. And loading does not tell the friend.
            self.assertEqual([['told:kept'], []], heard())
        with patch.dict(registry.TOLD, {'later': lambda f, i: True}):
            self.room.save()  # knows it: forgets nothing
            self.assertIn('later', saves.snapshot(self.room)['longTalks'])


@unittest.skipUnless(shutil.which('node'), 'node is needed')
class Page(unittest.TestCase):
    def test_the_last_page_is_reported_once_for_each_opening(self):
        """The part of web/field/dialogue.js that reports, with the page around it left out."""
        text = (WEB/'field/dialogue.js').read_text(encoding='utf-8')
        report = next(line for line in text.splitlines() if "send('heard'" in line)
        update = text[text.index('export function updateStory'):text.index('export function storyKey')]
        script = '''
          let storyPoint=null, storyLine=0, reading=null, left=null, opened=0, openedAt=0, heardOut=null, answered=null, answeredUntil=0
          const sent=[], send=(...a)=>sent.push(a), readOn=()=>null, leaveOff=()=>{}, goOn=()=>0, showPhoto=()=>{}
          const $=()=>({classList:{add(){}}}), closeStory=()=>{storyPoint=null;storyLine=0}
          function paintStory(){const point=storyPoint, last=storyLine===point.dialogue.length-1
          %s
          }
          %s
          const page=(ticket,texts,long=true)=>({ticket,long,dialogue:texts.map(text=>({text}))}), out=[]
          const next=()=>{storyLine++;paintStory()}, look=()=>out.push(sent.splice(0).map(a=>a[1]))
          updateStory(page(7,['a','b'])); look()
          next(); paintStory(); look()
          updateStory(page(7,['a','b','c'])); look()   // more to read
          next(); look()
          updateStory(null); updateStory(page(7,['x'])); look()   // the server started again
          updateStory(page(8,['x'],false)); look()
          console.log(JSON.stringify(out))''' % (report, update.replace('export ', ''))
        run = subprocess.run(['node', '--input-type=module', '-e', script], capture_output=True, text=True)
        self.assertEqual(run.returncode, 0, run.stderr)
        self.assertEqual([[], [7], [], [7], [7], []], json.loads(run.stdout))


if __name__ == '__main__':
    unittest.main()
