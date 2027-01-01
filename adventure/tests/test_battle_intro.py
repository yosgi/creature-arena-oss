"""The transition into a battle (web/battle_intro.js): pure functions, the file list, and the
promise not to delay the start.
"""
import json
import re
import shutil
import subprocess
import unittest
from pathlib import Path

from transport.resources import FILES

WEB = Path(__file__).resolve().parents[1] / 'web'


def node(body):
    code = f"import * as m from {json.dumps((WEB / 'battle_intro.js').as_uri())};const out=(()=>{{{body}}})();console.log(JSON.stringify(out))"
    # Through standard input: Linux allows only 128 KB for one argument.
    run = subprocess.run(['node', '--input-type=module', '-'], input=code, capture_output=True, text=True, timeout=30)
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
        from field.catalog import WORLD
        looks = WORLD['looks']
        kinds = node('return [m.sceneryFor(),m.sceneryFor({},true),m.sceneryFor({frost:1}),m.sceneryFor({crystal:1}),m.sceneryFor({detail:"shells"}),'
                     f'...Object.values({json.dumps(looks)}).map(x=>m.sceneryFor(x))]')
        self.assertEqual(kinds[:5], ['grass', 'indoor', 'snow', 'rock', 'sand'])
        self.assertGreater(len(kinds), 15)
        self.assertEqual(set(kinds), {'grass', 'indoor', 'snow', 'cave', 'sand', 'rock'})

    def test_only_what_lies_under_a_roof_is_a_cave(self):
        """The red canyon was shown as a purple cave, for its crystals."""
        from battle.scenery import GROUND
        from world.looks import LOOKS
        kinds = dict(zip(LOOKS, node('return [%s]' % ','.join(
            f'm.sceneryFor({json.dumps(look)},false,false,{json.dumps(GROUND[zone])})' for zone, look in LOOKS.items()))))
        self.assertEqual({'moonview_cave', 'sand_halls', 'lab_yard'}, {zone for zone, kind in kinds.items() if kind == 'cave'})
        self.assertEqual(('rock', 'snow', 'paved', 'grass', 'grass', 'sand'), tuple(kinds[zone] for zone in (
            'red_rock_valley', 'north_wind', 'maple_bridge', 'mist_pines', 'windmill_meadow', 'white_sand')))

    def test_a_room_has_a_wall_in_its_own_colours(self):
        self.assertEqual(['indoor', 'cave'], node("return [m.sceneryFor({},true,false,'wood'),m.sceneryFor({},true,false,'cave')]"))
        spec = dict(wall=dict(hex='#112233', low=dict(hex='#445566'), beam='#778899'), floor=dict(hex='#aabbcc'))
        school, gym, shop, plain = node(f'const s={json.dumps(spec)};return [m.wallOf("room.old_school"),m.wallOf("room.wind_gym",s),m.wallOf("room.bakery",s),m.wallOf()]')
        self.assertEqual(['school', 'gym', 'shop', 'shop'], [q['kind'] for q in (school, gym, shop, plain)])
        self.assertEqual(('#112233', '#445566', '#778899', '#aabbcc'), tuple(gym[k] for k in ('wall', 'low', 'beam', 'floor')))
        for q in (school, gym, shop, plain):
            for part in ('wall', 'low', 'trim', 'beam', 'floor'):
                self.assertRegex(q[part], r'^#[0-9a-f]{6}$')

    def test_a_battle_on_the_beach_of_a_green_region_shows_sand(self):
        self.assertEqual(['sand', 'indoor', 'grass'],
                         node('return [m.sceneryFor({},false,true),m.sceneryFor({},true,true),m.sceneryFor({},false,false)]'))

    def test_the_ground_of_the_battle_lies_there_from_the_first_picture(self):
        """A sunny beach before a fight in the water, and before one between burning houses."""
        ask = 'm.sceneryFor({detail:"shells"},%s,true,%s)'
        self.assertEqual(['water', 'grass', 'sand', 'sand', 'indoor', 'snow'], node('return [%s]' % ','.join((
            ask % ('false', '"water"'), ask % ('false', '"grass"'), ask % ('false', '"sand"'),
            ask % ('false', '"neutral"'), ask % ('true', '"water"'), 'm.sceneryFor({frost:1},false,false,"neutral")'))))

    def test_behind_the_battle_grows_what_grows_on_the_map(self):
        """Pines and mist in the pine woods, autumn in Maple Town; the green maps stay as they were."""
        from world.looks import LOOKS
        kinds = dict(zip(LOOKS, node('return [' + ','.join(f'm.wildsOf({json.dumps(look)})' for look in LOOKS.values()) + ']')))
        self.assertEqual({'mist_pines', 'starfall_lake', 'fog_woods', 'deepwood'}, {z for z, k in kinds.items() if k['trees'] == 'pine'})
        self.assertEqual({'maple_wood', 'maple_bridge', 'persimmon_lane'}, {z for z, k in kinds.items() if k['trees'] == 'maple'})
        self.assertTrue(kinds['mist_pines']['mist'] and kinds['fog_woods']['mist'])
        plain = kinds['tide_town']
        for z in ('ranch', 'windmill_meadow', 'evergreen_wood', 'orchard_slope'):  # the ranch has one maple, on green grass
            self.assertEqual(plain, kinds[z], z)
        green = lambda hex: int(hex[3:5], 16) > int(hex[1:3], 16)
        for z in ('maple_wood', 'maple_bridge'):
            self.assertFalse(green(kinds[z]['far']) or green(kinds[z]['cover']), z)
        self.assertTrue(green(plain['far']) and green(plain['cover']))

    def test_smoke_hangs_over_burning_houses_day_and_night(self):
        for minute in (12*60, 23*60):
            over, clear = node(f'const o=m.skyOver({minute});return [m.smoky(o),o]')
            top, low = (tuple(int(over['bands'][n][k:k+2], 16) for k in (1, 3, 5)) for n in (0, 4))
            self.assertTrue(low[0] > low[1] > low[2] and sum(low) > sum(top), over['bands'])
            self.assertLess(sum(top), 200)
            self.assertEqual((0, False), (over['stars'], over['clouds']))
            self.assertLess(sum(over['tint']), sum(clear['tint']))

    def sky(self, *asked):
        return node('return %s.map(a=>m.skyOver(...a))' % json.dumps(asked))

    def test_the_sky_is_the_one_over_the_field(self):
        def light(hex):
            return sum(int(hex[i:i+2], 16) for i in (1, 3, 5))/3
        early, noon, evening, night = self.sky([6.9*60], [12*60], [18*60], [23*60])
        self.assertEqual([0, 0, 0, 1], [s['stars'] for s in (early, noon, evening, night)])
        self.assertGreater(light(early['bands'][4]), 200)  # nearly seven in the morning is day
        self.assertLess(light(night['bands'][0]), 60)
        self.assertEqual([True, True, False], [s['clouds'] for s in (early, noon, night)])
        self.assertEqual([1, 1, 1], noon['tint'])
        self.assertLess(night['tint'][0], .6)
        # Nothing jumps from one minute to the next, midnight included.
        day = self.sky(*([m] for m in range(0, 1441, 4)))
        for a, b in zip(day, day[1:]):
            for x, y in zip(a['bands'], b['bands']):
                self.assertLess(abs(light(x)-light(y)), 12)
        self.assertEqual(day[0], day[-1])

    def test_the_weather_too(self):
        from world.sky import SKY, RAIN_TURN
        snow = dict(particles='snow')
        for weather in {*SKY, *RAIN_TURN}:
            for hour in (0, 6, 12, 18):
                clear, now, cold = self.sky([hour*60], [hour*60, weather], [hour*60, weather, snow])
                wet = weather not in ('晴', '薄雾')
                self.assertEqual(('rain' if wet else '', 'snow' if wet else ''), (now['fall'], cold['fall']), weather)
                self.assertEqual(weather == '晴', clear == now, weather)
                if weather != '晴':
                    self.assertEqual((0, False), (now['stars'], now['clouds']))

    def test_the_intro_gets_the_hour_and_the_weather(self):
        start = (WEB / 'game/battle_start.js').read_text(encoding='utf-8')
        self.assertIn('minutes: fieldMinutes, weather: fieldWeather', start)
        self.assertIn("noteTime(state.scene.minutes ?? 720, state.scene.trip?.sky || '')",
                      (WEB / 'game/connection.js').read_text(encoding='utf-8'))

    def test_both_seats_say_the_same_line(self):
        lines = node("const n={mine:'喵喵',foe:'可达鸭'};return [m.introLine('abc',n),m.introLine('abc',n),"
                     "...Array.from({length:40},(_,k)=>m.introLine('f'+k,n)),m.introLine('',n),m.introLine('abc',{...n,trial:'潮汐道馆'})]")
        self.assertEqual(lines[0], lines[1])
        self.assertGreaterEqual(len(set(lines)), 4)
        self.assertNotIn('undefined', ''.join(lines))


# Fake page and fake clock that only keep records, enough to really run the state machine of
# createIntro.
FAKE_PAGE = r'''
let now=0,queue=[],reveals=0,since=0
Object.defineProperty(globalThis,'performance',{value:{now:()=>now},configurable:true})
globalThis.setTimeout=(fn,ms)=>{const t={fn,at:now+Math.max(0,ms)};queue.push(t);return t}
globalThis.clearTimeout=t=>{queue=queue.filter(x=>x!==t)}
const run=ms=>{const end=now+ms;for(;;){const t=queue.filter(x=>x.at<=end).sort((a,b)=>a.at-b.at)[0];if(!t)break;queue=queue.filter(x=>x!==t);now=Math.max(now,t.at);t.fn()}now=end}
const ctx=new Proxy({},{get:()=>()=>({}),set:()=>true})
const el=()=>({style:{},dataset:{},kids:[],append(...k){this.kids.push(...k)},prepend(k){this.kids.push(k)},appendChild(k){this.kids.push(k);return k},
  setAttribute(){},classList:{add(){},toggle(){}},getContext:()=>ctx,remove(){this.gone=true},animate:()=>({cancel(){},finish(){}})})
globalThis.document={createElement:el}
const nodes=[]
const root={insertBefore:n=>nodes.push(n),querySelector:()=>null,querySelectorAll:()=>nodes.filter(n=>!n.gone)}
const make=(o={})=>m.createIntro({root,onReveal:()=>reveals++,since:()=>since,...o})
const begin=(it,o={})=>it.start({id:'f1',width:400,height:600,look:{},team:[{sheet:null}],foe:{sheet:null},line:'x',...o})
'''


@unittest.skipUnless(shutil.which('node'), 'node is required')
class Lifecycle(unittest.TestCase):
    def countdown(self, seconds, before=2000):
        """Once the battlefield is ready, ask every 75 ms at the pace of the server. Returns (time
        of the reveal in ms, seconds left).
        """
        return node(FAKE_PAGE + f"const it=make();begin(it);run({before});let left={seconds};const t0=now;"
                    "for(let k=0;k<80;k++){if(it.ready(left))return [now-t0,left];run(75);left=Math.max(0,left-.075)}return null")

    def test_ending_plays_in_full_for_every_countdown(self):
        # 1.5 seconds in the wild, 2 for a shared challenge, 3 by default: the ending is played
        # completely without jumping to closed, and the reveal is over before the fight starts.
        encounter = (WEB.parent / 'server/battle/encounter.py').read_text()
        wild = float(re.search(r"count'?\]?\s*=\s*([\d.]+)", encounter)[1])
        self.assertEqual(wild, 1.5)
        times = node('return m.TIMES')
        for seconds in (wild, 2, 3):
            at, left = self.countdown(seconds)
            self.assertGreaterEqual(at, times['hop'] + times['shut'], seconds)
            self.assertGreaterEqual(left * 1000, times['reveal'], seconds)

    def test_late_message_opens_at_once(self):
        self.assertEqual(self.countdown(.5)[0], 0)
        self.assertEqual(self.countdown(0)[0], 0)

    def test_fight_starting_during_the_ending_opens_at_once(self):
        got = node(FAKE_PAGE + 'const it=make();begin(it);run(2000);const a=it.ready(3);run(100);return [a,it.ready(2.9),it.ready(0),it.busy,reveals]')
        self.assertEqual(got, [False, False, True, False, 0])

    def test_arena_ready_early_skips_the_jog(self):
        got = node(FAKE_PAGE + 'const it=make();begin(it);run(100);const a=it.ready(3);run(259);const b=reveals;run(2);return [a,b,reveals,it.busy]')
        self.assertEqual(got, [False, 0, 1, False])

    def test_stop_clears_everything_in_every_phase(self):
        for lead, ask in ((100, False), (2000, False), (2000, True)):
            got = node(FAKE_PAGE + f"const it=make();begin(it);run({lead});{'it.ready(3);' if ask else ''}it.stop();run(3000);"
                       "return [reveals,queue.length,nodes.filter(n=>!n.gone).length,it.busy,it.ready(3)]")
            self.assertEqual(got, [0, 0, 0, False, True])

    def test_open_removes_the_scene_and_a_second_fight_replays(self):
        got = node(FAKE_PAGE + "const it=make();begin(it);run(2000);it.ready(3);run(500);it.open(null);run(500);"
                   "const gone=nodes.every(n=>n.gone);begin(it,{id:'f2'});return [gone,it.busy,it.id]")
        self.assertEqual(got, [True, True, 'f2'])

    def test_the_bar_takes_its_place_while_the_ball_is_closed(self):
        """It lay on the field until the ball had gone, and jumped to the side a second into the countdown."""
        got = node(FAKE_PAGE + "globalThis.getComputedStyle=()=>({});const it=make();begin(it);run(2000);it.ready(3);"
                   "const before='opening' in nodes[0].dataset;run(500);it.open(null);return [before,'opening' in nodes[0].dataset,!!nodes[0].gone]")
        self.assertEqual([False, True, False], got)
        for name in ('battle', 'ui_size'):
            for rule in re.findall(r'#game:has\(\.battleIntro.*', (WEB / f'css/{name}.css').read_text()):
                self.assertIn('.battleIntro:not([data-opening])', rule)

    def test_every_scene_is_built(self):
        looks = [dict(), dict(particles='snow', detail='snow'), dict(roof=1), dict(crystal=1),
                 dict(pine=True, haze=True), dict(maple='all')]
        got = node(FAKE_PAGE + "let n=0;const it=make();for(const look of %s)for(const indoor of [false,true])for(const weather of ['','薄雾','雷雨'])for(const minutes of [undefined,0,414,1080]){"
                   "begin(it,{id:'f'+n++,look,indoor,weather,minutes})}return n" % json.dumps(looks))
        self.assertEqual(144, got)

    def test_reduced_motion_opens_without_an_ending(self):
        got = node(FAKE_PAGE + 'const it=make({reduced:()=>true});begin(it);return [it.busy,it.ready(3),nodes.every(n=>n.gone),queue.length]')
        self.assertEqual(got, [True, True, True, 0])


class DuelOpponent(unittest.TestCase):
    def test_each_side_faces_the_other_lead(self):
        from field.challenges import DUELS
        from battle.trials import Trial
        from field.wild import Field
        for host in (0, 1):
            field = Field([dict(partner=0), dict(partner=1)], False, seed=1)
            trial = Trial(field, host, DUELS['duel'], True)
            leads = [field.books[i][field.players[i]['slot']]['form'] for i in (0, 1)]
            self.assertNotEqual(*leads)
            self.assertEqual([trial.scene(i)['key'] for i in (0, 1)], leads[::-1])


class Wiring(unittest.TestCase):
    def setUp(self):
        self.intro = (WEB / 'battle_intro.js').read_text()
        self.game = (WEB / 'game/arena.js').read_text()

    def test_module_is_served(self):
        self.assertEqual(FILES['/battle_intro.js'], WEB / 'battle_intro.js')

    def test_transition_never_costs_more_than_a_second(self):
        times = {k: int(v) for k, v in re.findall(r'(\w+): (\d+)', re.search(r'export const TIMES = \{(.*?)\}', self.intro)[1])}
        self.assertLess(times['hop'] + times['shut'] + times['reveal'], 1000)
        self.assertLess(times['close'], 500)

    def test_arena_visibility_is_always_a_boolean(self):
        # classList.toggle(name, undefined) inverts the class. A shared challenge has no `joining`
        # in its scene, which once made the battlefield flash.
        self.assertIn("classList.toggle('active', !!on)", self.game)
        self.assertIn('const up = !!(f.id === this.showing', self.game)

    def test_only_compositor_friendly_animation(self):
        self.assertNotRegex(self.intro, r"steps\(\d")
        self.assertNotIn('requestAnimationFrame', self.intro)

    def test_loading_arena_stays_on_screen(self):
        # WebKit refreshes a frame outside the screen as rarely as every 10 seconds, so a loaded
        # battlefield would wait for seconds (measured in the Mac app).
        css = (WEB / 'style.css').read_text()
        rule = re.search(r'#game:has\(#loading:not\(\[hidden\]\)\) \.engine \{(.*?)\}', css, re.S)[1]
        self.assertIn('visibility: visible', rule)
        self.assertIn('transform: translate(-50%, -50%)', rule)


if __name__ == '__main__':
    unittest.main()
