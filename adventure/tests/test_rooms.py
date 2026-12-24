"""Rooms with a plan of their own: what the server says about them and what is drawn fits together."""
import json
import shutil
import subprocess
import unittest
from collections import deque
from pathlib import Path
from unittest.mock import patch

from world import rooms
from world.rooms import MODULES, ROOMS, exit_of, problems

ROOT = Path(__file__).resolve().parents[1]
WEB = (ROOT/'web/rooms').as_uri()

DRAWN = '''
const rows = JSON.parse(process.argv[1])
const {paintRoom, ROOMS} = await import(%r)
const {skyNow, paintPane, sunlight, shade, moment} = await import(%r)
const out = {}
for (const id in rows) {
  if (!ROOMS[id]) { out[id] = null; continue }
  const {plan, p, things} = paintRoom(id, rows[id]), {W, H, floor} = plan, spec = ROOMS[id], windows = spec.windows || []
  // How many of the 576 pixels of a cell are floor.
  const cells = rows[id].map((row, j) => [...row].map((_, i) => { let n = 0; for (let k = 0; k < 576; k++) n += floor[(j * 24 + (k / 24 | 0)) * W + i * 24 + k %% 24]; return n }))
  const lit = []
  for (const h of [3, 9, 12, 18, 22]) {
    const S = skyNow(h * 60, h === 9 ? .6 : 0), sun = sunlight(plan, windows, S)
    let ground = 0, spill = 0
    for (let n = 0; n < W * H; n++) if (sun.ground.data[n * 4 + 3]) { ground++; if (!floor[n]) spill++ }
    windows.forEach((w, n) => paintPane(w, S, n))
    lit.push([h, ground, spill, !!shade(plan, spec.lamps || [], S)])
  }
  out[id] = {cells, lit, of: [...new Set(things.map(q => q.of).filter(n => n != null))],
    base: things.filter(q => q.of != null).map(q => [q.of, q.x, q.base ?? q.y]),
    panes: windows.map(w => p.data[((w.y + (w.h >> 1)) * W + w.x - 1) * 4 + 3])}
}
console.log(JSON.stringify(out))
''' % (WEB+'/rooms.js', WEB+'/daylight.js')


class Plans(unittest.TestCase):
    def test_no_room_was_left_out(self):
        for module in MODULES.values():
            for rid, room in module.ROOMS.items():
                self.assertEqual([], problems(room), rid)
                self.assertIn(rid, ROOMS)

    def test_a_wrong_room_is_named_and_left_out(self):
        good = ROOMS['room.bakery']
        self.assertEqual([], problems(good))
        for change in (dict(plan=good['plan'][:-1]), dict(plan=good['plan'][:4]), dict(keeper=(9, 5)),
                       dict(keeper=(0, 0)), dict(post=(1, 3)), dict(furniture=good['furniture'][:1]),
                       dict(furniture=[('x', 0, 0, 1, 1, '')])):
            self.assertTrue(problems({**good, **change}), change)
        lacking = {k: v for k, v in good.items() if k != 'post'}
        self.assertTrue(problems(lacking))
        module = type('Module', (), dict(ROOMS={'room.bakery': good, 'room.wrong': lacking}))
        with patch.object(rooms, 'MODULES', dict(test=module)), self.assertLogs(rooms.log) as said:
            self.assertEqual(['room.bakery'], list(rooms.table()))
        self.assertIn('room.wrong', said.output[0])

    def test_what_shows_the_sky_speaks_of_the_sky_of_now(self):
        def say(sky, night):
            return rooms.words('room.lab', 4, 'day', sky, night)
        night = ROOMS['room.lab']['other'][4]['night']
        self.assertEqual('day', say('晴', False))
        self.assertEqual(night, say('晴', True))
        self.assertEqual(3, len({say('雷雨', True), say('薄雾', True), night}))
        self.assertEqual(say('小雨', False), say('雷雨', True))
        self.assertEqual('text', rooms.words('room.lab', 0, 'text', '晴', True))
        self.assertEqual('text', rooms.words('no.room', 0, 'text', '晴', True))
        room = dict(ROOMS['room.lab'], other={99: {'night': '…'}})
        self.assertTrue(problems(room))

    def test_shape(self):
        for rid, room in ROOMS.items():
            with self.subTest(rid):
                rows = room['plan']
                self.assertEqual(len({len(r) for r in rows}), 1)
                x, y = exit_of(rows)
                self.assertEqual(y, len(rows)-2)
                self.assertEqual(rows[y].count('.'), 1)
                self.assertEqual(set(rows[-1]), {'#'})
                # The wall behind every floor needs its height.
                for i in range(len(rows[0])):
                    self.assertNotIn('.', ''.join(r[i] for r in rows[:3]))

    def test_everything_is_in_reach(self):
        for rid, room in ROOMS.items():
            with self.subTest(rid):
                rows = room['plan']
                taken = {(x+i, y+j) for _, x, y, w, h, *_ in room['furniture']
                         for i in range(w) for j in range(h)}
                free = {(x, y) for y, r in enumerate(rows) for x, c in enumerate(r) if c == '.'}-taken
                seen, todo = {exit_of(rows)}, deque([exit_of(rows)])
                while todo:
                    x, y = todo.popleft()
                    for c in ((x+1, y), (x-1, y), (x, y+1), (x, y-1)):
                        if c in free and c not in seen:
                            seen.add(c)
                            todo.append(c)
                self.assertEqual(free, seen)
                x, y = room['inspect']
                self.assertTrue({(x, y), (x, y+1)} & seen)
                for name, x, y, w, h, *_ in room['furniture']:
                    around = {(x+i, y+j) for i in range(-1, w+1) for j in range(-1, h+1)}
                    self.assertTrue(around & seen, name)


@unittest.skipUnless(shutil.which('node'), 'needs node')
class Pictures(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        rows = json.dumps({rid: r['plan'] for rid, r in ROOMS.items()})
        done = subprocess.run(['node', '--input-type=module', '-e', DRAWN, rows], capture_output=True,
                              text=True, timeout=120)
        if done.returncode:
            raise AssertionError(done.stderr[-2000:])
        cls.drawn = json.loads(done.stdout)

    def test_floor_lies_where_people_walk(self):
        for rid, room in ROOMS.items():
            with self.subTest(rid):
                self.assertIsNotNone(self.drawn[rid], 'no picture in web/rooms')
                ex = exit_of(room['plan'])
                for y, row in enumerate(room['plan']):
                    for x, cell in enumerate(row):
                        if (x, y) == ex:
                            continue
                        part = self.drawn[rid]['cells'][y][x]/576
                        # A round wall may cut a corner off, but nothing that looks free is closed.
                        if cell == '.':
                            self.assertGreater(part, .7, (x, y))
                        else:
                            self.assertLess(part, .97, (x, y))

    def test_every_piece_is_drawn_where_it_stands(self):
        for rid, room in ROOMS.items():
            with self.subTest(rid):
                self.assertEqual(sorted(self.drawn[rid]['of']), list(range(len(room['furniture']))))
                for n, x, y in self.drawn[rid]['base']:
                    name, a, b, w, h, *_ = room['furniture'][n]
                    self.assertTrue(a*24 <= x <= (a+w)*24, name)
                    self.assertTrue((b+h)*24-14 <= y <= (b+h)*24+1, name)

    def test_what_moves_belongs_to_a_piece_and_lies_in_the_room(self):
        code = "const {ROOMS}=await import(%s); console.log(JSON.stringify(Object.entries(ROOMS).map(([id,r])=>[id,r.moves||{}])))" % json.dumps(WEB+'/rooms.js')
        done = subprocess.run(['node', '--input-type=module', '-e', code], capture_output=True, text=True, timeout=60)
        self.assertEqual(0, done.returncode, done.stderr[-800:])
        for room, moves in json.loads(done.stdout):
            if room not in ROOMS:
                continue  # a gym: test_gyms.py
            plan = ROOMS[room]['plan']
            for of, (x0, y0, x1, y1) in moves.items():
                self.assertLess(int(of), len(ROOMS[room]['furniture']), room)
                self.assertTrue(0 <= x0 < x1 <= len(plan[0])*24 and 0 <= y0 < y1 <= len(plan)*24, (room, of))

    def test_light(self):
        for rid in ROOMS:
            with self.subTest(rid):
                for hour, ground, spill, lamps in self.drawn[rid]['lit']:
                    # A cellar or a cave may have no window.
                    if self.drawn[rid]['panes']:
                        self.assertGreater(ground, 0, hour)
                    else:
                        self.assertEqual(ground, 0, hour)
                    self.assertEqual(spill, 0, hour)
                    self.assertEqual(lamps, hour != 12, hour)
                self.assertNotIn(0, self.drawn[rid]['panes'])


if __name__ == '__main__':
    unittest.main()
