"""Three moments of the ranch as they are drawn: the lambs and the bottle (web/maps/ranch_flock.js), the
partner that flies off with the letter (web/maps/ranch_bird.js), and Xiaomang, who makes room at the lamb
(web/ranch_people.js)."""
import math
import json
import unittest
from math import cos, sin

from stories import ranch_stage
from stories.ranch_eggs import BIRDS
from test_map_ranch import HERE, WEB, node

STUBS = '''
const none = () => {}, c = new Proxy({}, { get: (o, k) => k in o ? o[k] : none, set: (o, k, v) => (o[k] = v, true) })
const at = p => p.map(v => Math.round(v))
'''


def page(name):
    return json.dumps((WEB/name).as_uri())


class Bottle(unittest.TestCase):
    def play(self, by, seconds=9, start=20, leave=None, dusk=99):
        """The three lambs in every picture: [where, size, face, animation]; `by`: from when on each
        side feeds; leave: when each walks away again; dusk: from when on it is dark."""
        return node(STUBS + f'''
          import {{ lambs, TEAT }} from {page('maps/ranch_flock.js')}
          const by = {json.dumps(by)}, leave = {json.dumps(leave or [99, 99])}, hold = {HERE['ranch_bottle']['hold']}, o = {{}}, out = []
          const art = new Proxy({{}}, {{ get: () => none }}), x = side => 45 * 24 + 12 + (side ? 15 : -15), y = 36 * 24 + 12
          for (let n = 0; n < {round(seconds*50)}; n++) {{
            const t = {start} + n / 50, objects = [], seen = [], on = by.map((from, side) => [side, n / 50 - from]).filter(q => q[1] >= 0)
            const live = on.filter(([side, age]) => age < hold && n / 50 < leave[side])
            const row = on.length ? {{ ago: Math.min(...on.map(q => q[1])), n: 1, by: live.map(([side, age]) => [side, age, 0, 0, 0, side]) }} : undefined
            const turns = []; c.rotate = a => turns.push(a)
            lambs.draw({{ t, o, objects, c, art, dark: n / 50 > {dusk} ? 1 : 0, people: [[x(0), y], [x(1), y]], row: () => row, view: {{ x: 0, y: 0, w: 2000, h: 2000 }},
              wild: (form, u, v, face, anim, size) => seen.push([u, v, size, face, anim]) }})
            out.push(objects.map(([, f]) => {{ seen.length = turns.length = 0; f(); return [...seen[0], turns[0] || 0] }}))
          }}
          console.log(JSON.stringify([out, TEAT, [x(0), x(1)], y]))''')

    def test_they_run_and_never_jump(self):
        for by in ([1], [9, 1], [1, 1.3], [1, 5]):
            frames = self.play(by, 24)[0]
            for a, b in zip(frames, frames[1:]):
                for (u, v, *_), (x, y, *_) in zip(a, b):
                    # The hops go up and down; along the ground nobody is faster than a run.
                    self.assertLess(abs(u-x), 4.5, by)
                    self.assertLess(abs(v-y), 9, by)

    def test_the_mouth_is_on_the_teat(self):
        frames, teat, sides, ground = self.play([1, 1])
        for frame in frames[round(3.2*50):round(6.3*50)]:
            drinking = [lamb for lamb in frame if lamb[5]]
            self.assertEqual(2, len(drinking))
            for u, v, size, face, _, turn in drinking:
                side = 0 if u < 45*24+12 else 1
                d = 1 if side else -1
                self.assertEqual(2 if side else 6, face)  # towards the bottle
                self.assertGreater(-turn*-d, 0)  # the head goes up
                  # The mouth of the sprite: 10 px in front of the feet, 6.8 above; it turns about the
                # hind feet, 9.5 px behind.
                a, b, w = 19.5*size, 6.8*size, abs(turn)
                mouth = [u+d*9.5*size-d*(a*cos(w)-b*sin(w)), v-(b*cos(w)+a*sin(w))]
                self.assertLess(abs(mouth[0]-sides[side]-d*teat[0]), 3)
                self.assertLess(abs(mouth[1]-ground-teat[1]), 3)

    def test_alone_they_take_turns(self):
        frames, *_ = self.play([1])
        who = [next((i for i, lamb in enumerate(frame) if lamb[5]), None) for frame in frames]
        self.assertEqual(2, len({n for n in who if n is not None}))

    def test_nobody_drinks_from_the_air(self):
        """Whoever walks away in the middle takes the bottle along: that lamb stops at once, looks round
        and runs to the others, while the other one goes on drinking."""
        x = 45*24+12
        for by, leave in (([1, 1.4], [2.5, 99]), ([1, 1.4], [99, 3]), ([1], [3])):
            frames = self.play(by, 12, leave=leave)[0]
            gone = min(leave)
            side = leave.index(gone)
            for n, frame in enumerate(frames):
                sides = {int(lamb[0] > x) for lamb in frame if lamb[5]}
                if n/50 > gone+.02:
                    self.assertNotIn(side, sides, (by, leave, n/50))
                if len(by) > 1 and gone < n/50 < 6:
                    self.assertIn(1-side, sides, (by, leave, n/50))
            for a, b in zip(frames, frames[1:]):
                self.assertTrue(all(abs(p[0]-q[0]) < 4.5 for p, q in zip(a, b)), (by, leave))

    def test_at_dusk_they_run_home(self):
        for by in ([1, 1.4], [1], []):
            frames = self.play(by, 16, dusk=3)[0]
            for a, b in zip(frames, frames[1:]):
                self.assertTrue(all(abs(p[0]-q[0]) < 4.5 and abs(p[1]-q[1]) < 9 for p, q in zip(a, b)), by)
            self.assertEqual(['Sleep']*3, [lamb[4] for lamb in frames[-1]], by)
            self.assertIn('Walk', {lamb[4] for frame in frames[-600:] for lamb in frame})

    def test_at_night_there_are_only_words(self):
        """The hours of the words are those in which the page has the lambs asleep."""
        from test_map_ranch import HOUR, RANCH, center, field
        f = field(False, None)
        for hour, asleep in ((18.1, False), (18.3, True), (23, True), (5.7, True), (5.9, False), (12, False)):
            f.life.offset += (hour-f.life.hour(f.now)) % 24*HOUR
            f.now += 9
            f.life.offset += (hour-f.life.hour(f.now)) % 24*HOUR
            f.players[0].update(region=RANCH, pos=list(center(*HERE['ranch_bottle']['at'])))
            f.play_use(0, 'ranch_bottle')
            row = next(p for p in f.view(0)['play'] if p['id'] == 'ranch_bottle')
            self.assertEqual(asleep, 'by' not in row, hour)
            self.assertEqual(asleep, f.notices[0][1] in HERE['ranch_bottle']['hours'][0][2], hour)
            row = next(r for r in f.play_view(0)['play'] if r['id'] == 'ranch_bottle')
            self.assertEqual('看看' if asleep else '喂奶', row['verb'], hour)
            self.assertEqual(asleep, (abs(hour-12)-5)/2 > .6)  # `dark` in world.js

    def test_the_milk_goes_down(self):
        got = node(f'''
          import {{ milk }} from {page('maps/ranch_flock.js')}
          console.log(JSON.stringify([0, 1, 2, 3, 4, 5, 6].map(milk)))''')
        self.assertEqual((1, 0), (got[0], got[-1]))
        self.assertEqual(sorted(got, reverse=True), got)


class Flight(unittest.TestCase):
    def test_higher_and_smaller_until_it_is_gone(self):
        way = node(f'''
          const B = await import({page('maps/ranch_bird.js')})
          console.log(JSON.stringify(Array.from({{ length: 64 }}, (_, n) => B.flying(n / 10, 500, 400))))''')
        up = way[30:]
        for a, b in zip(up, up[1:]):
            self.assertGreaterEqual(b['h'], a['h'])
            self.assertLessEqual(b['size'], a['size']+1e-9)
        self.assertGreater(up[-1]['h'], 250)
        self.assertLess(up[-1]['size'], .3)
        self.assertTrue(all(abs(a['x']-b['x']) < 20 and abs(a['h']-b['h']) < 20 for a, b in zip(way, way[1:])))

    def test_the_view_follows_and_comes_back_to_the_child(self):
        """Both halves of the couch in step: a picture apart, the picture would tear at the seam."""
        views = node(f'''
          const R = await import({page('ranch_people.js')}), out = []
          const kid = {{ at: [1020, 420], face: 6 }}, scene = {{ id: 1, cast: {{ kid }}, says: [] }}
          for (let n = 0; n < 900; n++) {{
            const t = 5 + n / 50, trip = {{ ranch: {{ t, hour: 10, acts: n > 200 ? {{ bird: {{ at: 9, spot: [1044, 420], form: 'pidgeot' }} }} : {{}} }}, spots: [], eggs: {{ scene: n > 50 && n < 760 ? scene : null, props: n > 50 && n < 760 ? [['letter_bird.letter', 42, 17, 'hand']] : [] }} }}
            out.push([0, 1].map(me => R.camera(trip, me, 950, 440, [950 + me * 24, 440], t, true).slice(0, 2)))
          }}
          console.log(JSON.stringify(out))''')
        self.assertTrue(all(a == b for a, b in views))
        self.assertEqual([950, 440], views[40][0])
        self.assertLess(views[200+round(5.5*50)][0][1], 260)  # up with the bird
        x, y = views[200+round(8.8*50)][0]  # at the child again, while it looks up
        self.assertLess(abs(x-1020)+abs(y-400), 40)
        self.assertEqual([950, 440], views[-1][0])
        for (a, _), (b, _) in zip(views, views[1:]):
            self.assertLess(abs(a[0]-b[0])+abs(a[1]-b[1]), 16)

    def test_both_pictures_of_a_split_screen_agree_on_both_cameras(self):
        """Each half works out where both cameras are (drawView in web/world.js), also in the very picture
        in which the bird sets off while they still come back from somebody who called, and whether one or both of them want to see it."""
        for far in (24, 900):
            with self.subTest(far=far):
                views = node(f'''
                  const R = await import({page('ranch_people.js')}), out = []
                  for (let n = 0; n < 500; n++) {{
                    const t = 5 + n / 50, trip = {{ ranch: {{ t, hour: 10, acts: n > 100 ? {{ bird: {{ at: 7, spot: [1044, 420], form: 'pidgeot' }} }} : {{}} }}, spots: [], point: null }}; trip.ranch.called = n > 40 && n < 95 ? [0, 1] : []
                    out.push([0, 1].map(() => [0, 1].map(k => R.camera(trip, k, 950, 440, [950 + k * {far}, 440], t, true).slice(0, 2))))
                  }}
                  console.log(JSON.stringify(out))''')
                self.assertTrue(all(first == second and first[0] == first[1] for first, second in views))
                moved = any(first[0] != [950, 440] for first, _ in views[200:])
                self.assertEqual(far == 24, moved)

    def test_a_long_way_back_takes_longer(self):
        """The picture glides home after a far look and does not race; a short way back is quick."""
        for x, most, frames in ((700, 12, 40), (50, 15, 95)):
            for shared in (False, True):
                views = node(f'''
                  const R = await import({page('ranch_people.js')}), out = []
                  for (let n = 0; n < 300; n++) {{
                    const t = 5 + n / 50, trip = {{ ranch: {{ t, hour: 10, acts: {{}}, called: n > 20 && n < 120 ? [0, 1] : [] }}, spots: [] }}
                    out.push([0, 1].map(() => [0, 1].map(k => R.camera(trip, k, {x} - k * 90, 600, [{x} - k * 90, 600], t, {str(shared).lower()}).slice(0, 2))))
                  }}
                  console.log(JSON.stringify(out))''')
                self.assertTrue(all(first == second for first, second in views))
                for k in (0, 1):
                    way = [first[k] for first, _ in views]
                    self.assertEqual([32*24+12, 30*24+12], way[118])
                    steps = [math.dist(a, b) for a, b in zip(way[118:], way[119:])]
                    self.assertLess(max(steps), most)
                    self.assertLess(sum(s > 0 for s in steps), frames)
                    self.assertEqual([x-k*90, 600], way[-1])
                if shared:  # both halves are as far on their way at any moment
                    for first, _ in views:
                        part = [(first[k][1]-600)/132 for k in (0, 1)]
                        self.assertAlmostEqual(part[0], part[1])

    def test_only_whoever_is_called_looks_away(self):
        """In two halves the friend goes on seeing themselves; in one picture nothing moves for one of them."""
        for shared, parted in ((False, True), (True, False)):
            views = node(f'''
              const R = await import({page('ranch_people.js')}), out = []
              for (let n = 0; n < 200; n++) {{
                const t = 5 + n / 50, trip = {{ ranch: {{ t, hour: 10, acts: {{}}, called: n > 20 ? [0] : [] }}, spots: [] }}
                out.push([0, 1].map(() => [0, 1].map(k => R.camera(trip, k, 500 + k * 900, 440, [560 + k * 900, 440], t, {str(shared).lower()}, {str(parted).lower()}))))
              }}
              console.log(JSON.stringify(out))''')
            self.assertTrue(all(first == second for first, second in views))
            self.assertTrue(all(first[1][:2] == [1400, 440] for first, _ in views))
            # He is as far beside the middle as the trainer was before.
            self.assertEqual([500, 440] if shared else [32*24+12-60, 30*24+12], views[-1][0][0][:2])
            self.assertEqual([False, 1] if parted else [], views[-1][0][0][2:])

    def test_other_maps_have_no_ranch(self):
        got = node(f'''
          const R = await import({page('ranch_people.js')})
          console.log(JSON.stringify([undefined, null, {{}}, {{ spots: [], eggs: {{ scene: null }} }}, {{ eggs: {{ scene: {{ cast: {{ kid: {{ at: [1, 2] }} }} }} }} }}]
            .map(trip => R.camera(trip, 0, 300, 200, [300, 200], 5, false))))''')
        self.assertEqual([[300, 200]]*5, got)

    def test_the_server_keeps_the_flight_until_it_is_over(self):
        code = (WEB/'maps/ranch_bird.js').read_text(encoding='utf-8')
        self.assertIn(f"OVER = {ranch_stage.SHOWS['bird']}\n", code)

    def test_every_messenger_has_a_mouth(self):
        """The tip of the face in the picture; from the side it is in front of the body."""
        from PIL import Image
        from transport import resources
        keys = {form: key for key, form in resources.species_by_id.items()}
        table = {}
        for form in [*BIRDS, 'mareep']:
            if form in resources.missing_art:
                continue
            name = f'{keys[form]}Idle'
            w, h, _ = resources.sprites[name]
            sheet = Image.open(resources.sprite_files[f'/{name}.png']).convert('RGBA')
            row = min(6, sheet.height//h-1)
            alpha = sheet.crop((0, row*h, w, row*h+h)).getchannel('A')
            table[form] = [w, h, list(alpha.tobytes()), alpha.point(lambda a: 255*(a > 128)).getbbox()]
        if not table:
            self.skipTest('the creatures are stand-ins')
        got = node(f'''
          const M = await import({page('world/mouth.js')}), T = {json.dumps(table)}
          console.log(JSON.stringify(Object.fromEntries(Object.entries(T).map(([form, [w, h, a]]) => {{
            const px = new Uint8Array(w * h * 4); a.forEach((v, n) => px[n * 4 + 3] = v)
            return [form, M.tip(px, w, h, M.OWN[form])] }}))))''')
        for form, (x, y) in got.items():
            left, top, right, bottom = table[form][3]
            with self.subTest(form):
                self.assertLess(x, 0)
                self.assertGreaterEqual(x, -(right-left)/2-.5)
                self.assertLess(y, -(bottom-top)*.2)
                self.assertGreater(y, -(bottom-top))


class Xiaomang(unittest.TestCase):
    def test_she_never_stands_where_somebody_lays_the_blanket(self):
        """Her place beside the lamb is free as soon as somebody is there; she watches from behind the
        parasol the whole time, and comes back when they have left."""
        got = node(STUBS + f'''
          const R = await import({page('ranch_people.js')}), seen = [], out = []
          const art = new Proxy({{ hero: (look, x, y, face) => seen.push([look, x, y, face]) }}, {{ get: (o, k) => k in o ? o[k] : none }})
          const s = {{ id: 'ranch_fraud', trainer: 8, mood: 'crying', state: '' }}
          for (let n = 0; n < 17 * 50 * 3; n++) {{
            const t = 100 + n / 50, there = n > 17 * 50 + 500 && n < 17 * 50 + 1100, objects = []
            seen.length = 0
            R.pair(art, c, objects, s, 800, 700, [700, 760], t, 17 * 9 + n / 50, 0, 0, there, there && n > 17 * 50 + 550 && n < 17 * 50 + 850)
            objects.forEach(([, f]) => f())
            const mate = seen.find(q => q[0] !== 8)
            out.push([there, mate[1] - 800, mate[2] - 772, mate[3]])
          }}
          console.log(JSON.stringify(out))''')
        # On her knees she is drawn 5 px lower; her feet stay where they are.
        got = [[there, x, 2 if y == 7 else y, face] for there, x, y, face in got]
        start = 17*50+500
        self.assertTrue(any(y > -5 for there, _, y, _ in got[:start]))  # she crouches beside it before
        for n, (there, x, y, face) in enumerate(got):
            if there and n > start+45:
                self.assertLess(y, -30, n)
            if start+150 < n < 17*50+850:
                self.assertEqual((-35, 0), (round(y), face), n)
        self.assertTrue(any(y > -5 for there, _, y, _ in got[17*50+1100:]))
        for n, ((_, a, b, _), (_, x, y, _)) in enumerate(zip(got, got[1:])):
            self.assertLess(abs(a-x)+abs(b-y), 3.5, (n, got[n:n+2]))


class Hands(unittest.TestCase):
    """People turn, hop or kneel; things move by themselves. Arms are only drawn low and close to the body."""
    def test_only_the_rake_is_held_and_low(self):
        got = node(f'''
          const {{ hands }} = await import({page('maps/ranch_motion.js')}), out = {{}}
          for (const id in hands) for (const side of [0, 1]) for (let n = 0; n < 8; n++) for (let s = .1; s < 5; s += .1)
            for (const h of hands[id]({{ art: {{}}, t: 40 + s }}, 500, 400, s, side, {{ n, by: [] }}).hands || []) if (h) out[id] = Math.min(out[id] ?? 0, h[1] - 400)
          console.log(JSON.stringify(out))''')
        self.assertEqual(['ranch_hay'], list(got))
        self.assertGreater(got['ranch_hay'], -10)

    def test_everybody_can_be_drawn_with_every_gesture(self):
        got = node(STUBS + f'''
          const R = await import({page('ranch_people.js')}), out = {{}}
          const ids = ['ranch_fraud', 'farm_kid', 'farm_weaver', 'farm_shepherd', 'farm_dairy']
          const said = [[], ...['wave', 'cheer', 'show', 'beg', 'block', 'shock'].map(p => ['axiang:' + p + ' xiaomang:show']), ...['jump', 'look', 'point'].map(p => ['kid:' + p])]
          let id = ''
          const art = new Proxy({{ imgs: {{}}, dressed: look => look, hero: (...a) => {{ out[id] = Math.max(out[id] || 0, a.length) }} }}, {{ get: (o, k) => k in o ? o[k] : none }})
          let t = 50
          for (id of ids) for (const acts of said) for (let n = 0; n < 40; n++) {{
            t += .25; art.acts = acts; art.talking = acts.length > 0
            const objects = [], s = {{ id, x: 20, y: 20, z: 6, trainer: 8, mood: 'calling', state: 'waiting' }}
            R.draw(art, c, objects, {{ ranch: {{ t, hour: 10, acts: {{}} }}, spots: [s] }}, {{ x: 0, y: 0, w: 900, h: 900 }}, t, {{}}, [{{ region: 6, pos: [420, 520] }}])
            objects.forEach(([, f]) => f())
          }}
          console.log(JSON.stringify(out))''')
        self.assertEqual({'ranch_fraud', 'farm_kid', 'farm_weaver', 'farm_shepherd', 'farm_dairy'}, set(got))
        self.assertLess(max(got.values()), 7)  # look, place, face, step and size: no hands

    def test_the_child_turns_with_the_bird_and_looks_after_it(self):
        got = node(STUBS + f'''
          const B = await import({page('maps/ranch_bird.js')}), art = new Proxy({{ imgs: {{}} }}, {{ get: (o, k) => o[k] || none }}), out = []
          const kid = {{ at: [500, 400], face: 6 }}
          for (let s = .1; s < 9; s += .1) {{
            B.flight(art, c, [], {{ at: 0, spot: [524, 400], form: 'pidgeot' }}, s, s, {{}}, {{ kid }})
            out.push([kid.face, B.flying(Math.min(s, 3), 524, 400).x - 500, s, kid.hands || null])
          }}
          console.log(JSON.stringify(out))''')
        for face, x, s, hands in got:
            self.assertEqual((2 if s < 3 and x < 0 else 6, None), (face, hands), s)
        self.assertEqual({2, 6}, {row[0] for row in got})

    def test_whoever_gets_the_letter_faces_the_child_and_a_companion_kneels(self):
        got = node(f'''
          const R = await import({page('ranch_people.js')}), out = []
          const spots = [{{ id: 'farm_kid', x: 42, y: 17, z: 3 }}, {{ id: 'ranch_sheep', x: 30, y: 30, z: 3 }}]
          const at = [[1020, 444], [1044, 444]], mail = t => R.withBlanket({{ spots, ranch: {{ t, acts: {{ letter: {{ way: 'mail', at: 1, seat: 0 }} }} }} }}, 0, at, 1020, 4, null, t)
          out.push([2, 3, 6].map(mail))
          const lamb = [[705, 740], [760, 740]], lay = t => R.withBlanket({{ spots, ranch: {{ t, acts: {{ blanket: {{ id: 'ranch_sheep', at: 100, seats: [1, 0], spot: [30, 30] }} }} }} }}, 1, lamb, 760, 0, null, t)
          out.push([103, 120].map(lay))
          console.log(JSON.stringify(out))''')
        (held, still, over), (kneels, up) = got
        for one in (held, still):
            self.assertEqual((4, None), (one['face'], one['hands']))
            x, y = one['keeps']
            self.assertTrue(8 <= abs(x) <= 13 and -13 <= y <= -5, one)  # beside the body, not behind it
        self.assertIsNone(over)
        self.assertEqual(('crouch', 2), (kneels['low'], kneels['face']))
        self.assertIsNone(up)

    def test_nothing_is_offered_while_the_hands_are_full(self):
        from test_map_ranch import RANCH, center, field, noon
        f = field(False, None)
        noon(f)
        f.players[0].update(region=RANCH, pos=list(center(*HERE['ranch_bottle']['at'])))
        f.players[1].update(region=RANCH, pos=list(center(20, 20)))
        f.play_use(0, 'ranch_bottle')
        f.now += 5
        play = f.view(0)['play']
        self.assertTrue(f.hushed(0))
        self.assertFalse(f.hushed(1))
        code = (WEB/'field/nearby.js').read_text(encoding='utf-8')
        one = next(line for line in code.splitlines() if 'busyHands=' in line).replace('export ', '')
        self.assertEqual([True, False], node(f'{one}; console.log(JSON.stringify([0, 1].map(i => busyHands({json.dumps(play)}, i))))'))
        f.now += 1
        self.assertFalse(f.hushed(0))


if __name__ == '__main__':
    unittest.main()
