"""战斗过场（web/battle_intro.js）：纯函数、文件登记，以及「不拖慢开战」的约定。"""
import json
import re
import shutil
import subprocess
import unittest
from pathlib import Path

from resources import FILES

WEB = Path(__file__).resolve().parent / 'web'


def node(body):
    code = f"import * as m from {json.dumps((WEB / 'battle_intro.js').as_uri())};const out=(()=>{{{body}}})();console.log(JSON.stringify(out))"
    run = subprocess.run(['node', '--input-type=module', '-e', code], capture_output=True, text=True, timeout=30)
    if run.returncode:
        raise AssertionError(run.stderr)
    return json.loads(run.stdout)


@unittest.skipUnless(shutil.which('node'), 'node is required')
class Pure(unittest.TestCase):
    def test_walk_frames_hold_and_cover_the_whole_cycle(self):
        frames = node('return m.heldFrames(4, 40)')
        self.assertEqual(len(frames), 8)
        self.assertEqual(frames[0], {'offset': 0, 'transform': 'translateX(0px)'})
        self.assertEqual(frames[-1], {'offset': 1, 'transform': 'translateX(-120px)'})
        offsets = [f['offset'] for f in frames]
        self.assertEqual(offsets, sorted(offsets))
        for k in range(0, 8, 2):
            self.assertEqual(frames[k]['transform'], frames[k + 1]['transform'])

    def test_last_paw_print_waits_for_the_arena(self):
        delays = node('return Array.from({length:8},(_,k)=>m.printDelay(k,4000,8))')
        self.assertEqual(delays[:7], [500, 1000, 1500, 2000, 2500, 3000, 3500])
        self.assertIsNone(delays[7])

    def test_expected_time_is_averaged_and_clamped(self):
        got = node('return [m.nextExpected(NaN,3000),m.nextExpected(0,3000),m.nextExpected(1000,3000),m.nextExpected(NaN,90000),m.nextExpected(NaN,5)]')
        self.assertEqual(got, [3000, 3000, 2000, 12000, 600])

    def test_scenery_follows_every_region(self):
        from wild import WORLD
        looks = WORLD['looks']
        kinds = node('return [m.sceneryFor(),m.sceneryFor({},true),m.sceneryFor({frost:1}),m.sceneryFor({crystal:1}),m.sceneryFor({detail:"shells"}),'
                     f'...Object.values({json.dumps(looks)}).map(x=>m.sceneryFor(x))]')
        self.assertEqual(kinds[:5], ['grass', 'indoor', 'snow', 'cave', 'sand'])
        self.assertGreater(len(kinds), 15)
        self.assertEqual(set(kinds), {'grass', 'indoor', 'snow', 'cave', 'sand'})

    def test_both_seats_say_the_same_line(self):
        lines = node("const n={mine:'喵喵',foe:'可达鸭'};return [m.introLine('abc',n),m.introLine('abc',n),"
                     "...Array.from({length:40},(_,k)=>m.introLine('f'+k,n)),m.introLine('',n),m.introLine('abc',{...n,trial:'潮汐道馆'})]")
        self.assertEqual(lines[0], lines[1])
        self.assertGreaterEqual(len(set(lines)), 4)
        self.assertNotIn('undefined', ''.join(lines))


class Wiring(unittest.TestCase):
    def setUp(self):
        self.intro = (WEB / 'battle_intro.js').read_text()
        self.game = (WEB / 'game.js').read_text()

    def test_module_is_served(self):
        self.assertEqual(FILES['/battle_intro.js'], WEB / 'battle_intro.js')

    def test_transition_never_costs_more_than_a_second(self):
        times = {k: int(v) for k, v in re.findall(r'(\w+): (\d+)', re.search(r'export const TIMES = \{(.*?)\}', self.intro)[1])}
        self.assertLess(times['hop'] + times['shut'] + times['reveal'], 1000)
        self.assertLess(times['close'], 500)

    def test_countdown_almost_over_skips_the_ending(self):
        self.assertIn('intro.ready(state.fight.count < 1.2)', self.game)

    def test_only_compositor_friendly_animation(self):
        self.assertNotRegex(self.intro, r"steps\(\d")
        self.assertNotIn('requestAnimationFrame', self.intro)

    def test_loading_arena_stays_on_screen(self):
        # 停在屏幕外时 WebKit 会把它降到最慢约 10 秒刷新一次，载好的战场要白等几秒（在 Mac 应用里实测过）。
        css = (WEB / 'style.css').read_text()
        rule = re.search(r'#game:has\(#loading:not\(\[hidden\]\)\) \.engine \{(.*?)\}', css, re.S)[1]
        self.assertIn('visibility: visible', rule)
        self.assertIn('transform: translate(-50%, -50%)', rule)


if __name__ == '__main__':
    unittest.main()
