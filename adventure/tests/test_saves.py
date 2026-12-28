"""Saves v2 and the migration: after reading v1 the team, bag, coins, flags, signposts, field
skills and position are unchanged.
"""
import gzip
import json
import tempfile
import unittest
from pathlib import Path
from unittest import mock

from battle.encounter import member
from rooms import saves
from rooms.room import Room
from world.regions import HOME, OUTDOORS, REGION_IDS, ROOMS, ROOM_POS, TOWN, Z, center, clear

FIXTURE = Path(__file__).resolve().parent/'fixtures'/'save_v1_sample.json'


def write(path, v):
    path.write_bytes(gzip.compress(json.dumps(v, ensure_ascii=False).encode()))


def read(path):
    return json.loads(gzip.decompress(path.read_bytes()))


def to_v1(v2):
    """Write a v2 save of the current code in the v1 format (integer indexes, evidence:16), as the
    old code would have.
    """
    index = {rid: n for n, rid in enumerate(saves.V1_REGIONS)}
    v = saves.remap(v2, lambda rid: index.get(rid))
    v['data']['seen'] = [{('evidence:%d' % index[k[9:]] if k.startswith('evidence:') else k): x
                          for k, x in row.items()} for row in v['data']['seen']]
    v['version'] = 1
    return v


def room(folder):
    r = Room()
    r.path = Path(folder)/'ABCDEFGH.gz'
    r.tokens = ['Alice', 'Bob']
    g = r.game
    for i in (0, 1):
        g.act(i, dict(rev=g.revision, action='ok', value=dict(name='小'+str(i), look=i)))
    for i in (0, 1):
        g.choose(i, [i])
    return r


def restored(path, key='Alice'):
    back = Room()
    back.path = path
    assert saves.restore(back, key)
    return back


class Migration(unittest.TestCase):
    def test_old_gym_save_resumes_in_lobby_and_keeps_staff_wins(self):
        gym = Z('room.maple_gym')
        guard = 'gym_staff:maple:0'
        with tempfile.TemporaryDirectory() as folder:
            r = room(folder)
            f = r.game.field
            f.players[0].update(region=gym, pos=center(5, 5))
            f.seen[0][guard] = '胜利'
            legacy = saves.snapshot(r)
            legacy.pop('gymLayout')
            write(r.path, legacy)
            migrated = restored(r.path)
            self.assertEqual(center(12, 18), migrated.game.field.players[0]['pos'])
            self.assertEqual('胜利', migrated.game.field.seen[0][guard])
            # Loading halfway through an unsolved room puts one back at the door; once solved, a
            # save in front of the leader stays there.
            migrated.game.field.flags['gym_open:maple'] = 'x'
            stage = center(12, 7)
            migrated.game.field.players[0]['pos'] = stage
            saves.checkpoint(migrated)
            self.assertEqual(stage, restored(r.path).game.field.players[0]['pos'])

    def test_real_v1_sample_loads(self):
        """fixtures/save_v1_sample.json is a real v1 save written by the code from before the
        migration.
        """
        v1 = json.loads(FIXTURE.read_text(encoding='utf-8'))
        self.assertEqual(1, v1['version'])
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder)/'ABCDEFGH.gz'
            write(path, v1)
            back = restored(path)
            f = back.game.field
            d = v1['data']
            # Team, book, flags, records and statistics come back unchanged.
            for k in ('books', 'party', 'flags', 'log', 'stats', 'now'):
                self.assertEqual(d[k], getattr(f, k), k)
            # Older populations get their first daily draw when visited.
            self.assertGreaterEqual(f.serial, d['serial'])
            self.assertTrue(all(f.local[z] for z in range(12)))
            self.assertFalse(f.local[Z('fog_harbor')])
            self.assertEqual(v1['life']['coins'], f.life.coins)
            # The friend's find under a boulder is gone from the map, so the first player gets theirs.
            self.assertEqual([dict(v1['life']['bags'][0], balls=5), v1['life']['bags'][1]],
                             f.life.bags)
            self.assertEqual(set(v1['found']), f.life.found)
            # Positions: number 16 in v1 is the old lighthouse, number 11 shipwreck bay.
            self.assertEqual('room.lighthouse', REGION_IDS[f.players[0]['region']])
            self.assertEqual('shipwreck_bay', REGION_IDS[f.players[1]['region']])
            for p, q in zip(v1['players'], f.players):
                self.assertEqual(p['pos'], q['pos'])
            # Rooms, signposts and visited places come back by id.
            # Two halves of an old save are one story now.
            self.assertEqual([{'room.photo_studio', 'room.lighthouse', 'room.wreck_hold'}]*2,
                             [{REGION_IDS[z] for z in s} for s in f.finds])
            self.assertEqual([{'red_rock_valley', 'starfall_lake', 'tide_town'}]*2,
                             [{REGION_IDS[z] for z in s} for s in f.signs])
            self.assertEqual(['tide_town', 'windmill_meadow', 'room.lighthouse',
                              'room.photo_studio'], [REGION_IDS[z] for z in f.visited[0]])
            self.assertEqual(['shipwreck_bay', 30, 30],
                             [REGION_IDS[f.markers[0][0]], *f.markers[0][1:]])
            # Evidence keys become room ids with the same content.
            self.assertEqual(d['seen'][0]['evidence:16'], f.seen[0]['evidence:room.lighthouse'])
            self.assertEqual(d['seen'][0]['evidence:13'], f.seen[0]['evidence:room.photo_studio'])
            self.assertNotIn('evidence:16', f.seen[0])
            # Field skills are saved by obstacle id, without a region index, and come back
            # unchanged.
            self.assertEqual({0: d['now']}, f.cleared)
            self.assertEqual({6: d['now']}, f.caches)
            # Wild partners stay, with the right region. A region that has any in the save is left
            # as it is; only one without any is filled.
            saved = {m['region'] for m in v1['monsters']}
            for z in saved:
                self.assertEqual(sorted(m['id'] for m in v1['monsters'] if m['region'] == z),
                                 sorted(f.local[z]))
            for m in v1['monsters']:
                self.assertEqual(m['region'], f.wild[m['id']]['region'])
            self.assertEqual({(4, 10, 11)}, set(f.harvest))
            # With a single badge the cap is still 10, so a partner at the cap has no next level.
            self.assertEqual(1, f.badge_count(0))
            self.assertIsNone(f.books[0][-1]['next'])
            # The loaded game runs as usual. The first save is v2, and the original file is kept
            # as a backup.
            f.tick(.075)
            back.game.view(0)
            back.save()
            v2 = read(path)
            self.assertEqual(2, v2['version'])
            self.assertEqual('room.lighthouse', v2['players'][0]['region'])
            self.assertIn('room.lighthouse', v2['finds'][0])
            self.assertTrue((Path(folder)/'ABCDEFGH.gz.v1.bak').exists())
            self.assertEqual(1, read(Path(folder)/'ABCDEFGH.gz.v1.bak')['version'])
            # Reading v2 again gives the same result.
            again = restored(path, 'Bob').game.field
            self.assertEqual(f.books, again.books)
            self.assertEqual(f.finds, again.finds)
            self.assertEqual(f.signs, again.signs)

    def test_v1_snapshot_round_trip(self):
        """A game played with the current code, written as v1 and read back, has exactly the same
        snapshot.
        """
        with tempfile.TemporaryDirectory() as folder:
            r = room(folder)
            f = r.game.field
            for room_z in (Z('room.lighthouse'), Z('room.wreck_hold')):
                f.players[0].update(region=room_z, pos=center(5, 3))
                f.walk_to[0] = (center(5, 3), ('inspect', room_z))
                f.arrive(0)
            f.add_mon(1, member('pichu', 5, Z('starfall_lake')))
            for i in (0, 1):
                f.signs[i].add(Z('ranch'))
                f.visited[i] += [Z('ranch'), Z('room.herder_hut')]
            f.markers[1] = [Z('ranch'), 12, 13]
            f.harvest[(Z('evergreen_wood'), 3, 4)] = f.now+30
            f.cleared[1] = f.now
            f.players[1].update(region=Z('ranch'), pos=center(30, 30))
            before = saves.snapshot(r)
            # A v1 save can only hold wild partners of the 12 home zones, so those of chapter one
            # are not compared.
            before['monsters'] = [m for m in before['monsters'] if m['region'] in saves.V1_REGIONS]
            # The same game written as v2 and as v1 reads back the same. Zones outside the 12 home
            # zones are empty in v1 and filled at random on loading, so only the home zones are
            # compared, without the ids of refills.
            def home_only(v):
                v['monsters'] = [m for m in v['monsters'] if m['region'] in saves.V1_REGIONS]
                v['data'].pop('serial', None)
                return v
            write(r.path, before)
            from_v2 = home_only(saves.snapshot(restored(r.path)))
            write(r.path, to_v1(before))
            from_v1 = home_only(saves.snapshot(restored(r.path)))
            before = home_only(json.loads(json.dumps(before)))
            self.assertEqual(from_v2, from_v1)
            # Compared with the state before saving, the only differences are defaults added on
            # loading (battling, emote) and tuples that JSON turned into lists.
            plain = lambda v: json.loads(json.dumps(v))
            for v in (before, from_v1):
                for p in v['players']:
                    p.pop('battling', None)
                for m in v['monsters']:
                    m.pop('emote', None)
            self.assertEqual(plain(before), plain(from_v1))

    def test_unknown_versions_are_refused(self):
        with tempfile.TemporaryDirectory() as folder:
            r = room(folder)
            r.save()
            for version in (99, 0, None, '2'):
                v = read(r.path)
                v['version'] = version
                write(r.path, v)
                back = Room()
                back.path = r.path
                with self.assertRaises(ValueError):
                    saves.restore(back, 'Alice')

    def test_unknown_region_ids_degrade(self):
        """An id that is not in the region tables: the player returns to Tide town, its entries
        are dropped, and nothing raises.
        """
        with tempfile.TemporaryDirectory() as folder:
            r = room(folder)
            r.save()
            v = read(r.path)
            v['players'][0]['region'] = 'gone_zone'
            v['finds'][0] = ['gone_room', 'room.bakery']
            v['data']['visited'][0] = ['tide_town', 'gone_zone']
            v['monsters'][0]['region'] = 'gone_zone'
            n = len(v['monsters'])
            write(r.path, v)
            f = restored(r.path).game.field
            self.assertEqual((TOWN, HOME), (f.players[0]['region'], f.players[0]['pos']))
            self.assertEqual({Z('room.bakery')}, f.finds[0])
            self.assertEqual([TOWN], f.visited[0])
            self.assertEqual(n-1, len(f.wild))
            for _ in range(3):
                f.tick(.075)

    def test_town_save_recovers_positions_covered_by_new_buildings(self):
        with tempfile.TemporaryDirectory() as folder:
            r = room(folder)
            r.save()
            data = read(r.path)
            _, x, y, *_ = ROOMS[ROOM_POS['room.lab']]
            blocked = center(x, y)
            player = data['players'][0]
            player.update(region='tide_town', pos=blocked)
            mon = next(m for m in data['monsters'] if m['region'] == 'tide_town')
            mon.update(pos=blocked, home=blocked)
            write(r.path, data)
            f = restored(r.path).game.field
            self.assertEqual(f.players[0]['region'], TOWN)
            for pos in (f.players[0]['pos'], f.wild[mon['id']]['pos'], f.wild[mon['id']]['home']):
                self.assertNotEqual(pos, blocked)
                self.assertTrue(clear(pos, TOWN))

    def test_two_badges_raise_the_cap_after_load(self):
        """Loading works out the cap from the badges: with two badges a partner at level 10 has a
        next level again.
        """
        v1 = json.loads(FIXTURE.read_text(encoding='utf-8'))
        v1['data']['seen'][0]['wind'] = '胜利'
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder)/'ABCDEFGH.gz'
            write(path, v1)
            f = restored(path).game.field
            self.assertEqual(2, f.badge_count(0))
            self.assertEqual(13, f.level_cap(0))
            top = f.books[0][-1]
            self.assertEqual((10, top['xp']), (top['level'], v1['data']['books'][0][-1]['xp']))
            self.assertIsNotNone(top['next'])
            # The badges belong to both, so the friend has the same cap.
            self.assertEqual(13, f.level_cap(1))


class NewZonesGetWild(unittest.TestCase):
    def test_zone_missing_from_the_save_is_filled_on_visit(self):
        """A newly added zone is populated on its first visit; other populations are unchanged."""
        from creatures.field_data import POOLS
        from field.population import POPULATION
        z = Z('fog_harbor')
        with tempfile.TemporaryDirectory() as folder:
            r = room(folder)
            r.save()
            v = read(r.path)
            here = lambda m: m['region'] in (z, 'fog_harbor')
            box = v['data'] if 'monsters' in v.get('data', {}) else v
            box['monsters'] = [m for m in box['monsters'] if not here(m)]
            kept = sorted(m['id'] for m in box['monsters'])
            v['data']['wild_days'].pop('fog_harbor')
            write(r.path, v)
            back = restored(r.path)
            f = back.game.field
            f.ensure_wild_day(z)
            self.assertEqual(POPULATION, len(f.local[z]))
            self.assertTrue({m['key'] for m in f.local[z].values()} <= set(POOLS[z]))
            # Every partner in the save is still there, and no refill takes its id.
            self.assertEqual(kept, sorted(i for i, m in f.wild.items() if m['region'] != z))
            # Save the filled world and read it again: filled zones come from the save and are not
            # filled twice.
            spots = sorted((m['key'], tuple(m['home'])) for m in back.game.field.local[z].values())
            back.save()
            again = restored(r.path).game.field
            self.assertEqual(spots, sorted((m['key'], tuple(m['home']))
                                           for m in again.local[z].values()))

    def test_no_swimmer_of_an_old_save_is_left_on_land(self):
        z = Z('starfall_lake')
        with tempfile.TemporaryDirectory() as folder:
            r = room(folder)
            f = r.game.field
            home = next(iter(f.local[z].values()))['home']
            gone, beaten, kept = (f.spawn(z, list(home), k) for k in ('lapras', 'dratini', 'wooper'))
            beaten['down'] = f.now+15  # somebody is about to throw a ball at this one
            r.save()
            back = restored(r.path).game.field
            # One that walks and is about as rare took its place.
            self.assertEqual(('mudkip', 4), (back.wild[gone['id']]['key'], back.wild[gone['id']]['rank']))
            self.assertEqual('dratini', back.wild[beaten['id']]['key'])
            self.assertEqual('wooper', back.wild[kept['id']]['key'])

    def test_a_called_swimmer_of_an_old_save_is_the_same_one_in_the_water(self):
        """What a habitat or the scent brought stays, without a rider and through the next save, too."""
        from unittest import mock
        from activities.mount_rules import roomy
        from world.regions import MAPS, cell
        z = Z('starfall_lake')
        for mark in (dict(habitat=3), dict(lured=True)):
            with tempfile.TemporaryDirectory() as folder:
                r = room(folder)
                f = r.game.field
                spot = list(next(iter(f.local[z].values()))['home'])
                m = f.spawn(z, spot, 'dratini')
                m.update(mark, level=9)
                r.save()
                with mock.patch('activities.sea_life.roomy', lambda *a: False):
                    dry = restored(r.path).game.field.wild[m['id']]
                # No room in the water: one that walks and is about as rare.
                self.assertEqual(('mudkip', 4, None), (dry['key'], dry['rank'], dry.get('water')))
                again = restored(r.path)
                g = again.game.field
                got = g.wild[m['id']]
                self.assertEqual(('dratini', 9, 5, True), (got['key'], got['level'], got['rank'], got['water']))
                self.assertTrue(roomy(z, got['pos']))
                x, y = cell(got['pos'])
                self.assertEqual('~', MAPS[z]['rows'][y][x])
                for _ in range(3):  # nobody rides here
                    g.tick_sea_life()
                    g.now += 30
                self.assertIn(m['id'], g.wild)
                again.save()
                third = restored(r.path).game.field.wild[m['id']]
                self.assertEqual(('dratini', list(got['pos'])), (third['key'], list(third['pos'])))

    def test_refill_drops_stale_respawns_and_never_reuses_ids(self):
        """Filling a zone drops refills the save still planned for it, or there would be too many;
        a serial that is too low in the save does not overwrite older partners.
        """
        from field.population import POPULATION
        z = Z('fog_harbor')
        with tempfile.TemporaryDirectory() as folder:
            r = room(folder)
            f = r.game.field
            f.respawn += [(f.now + 5, z, [240.0, 300.0])] * 10
            r.save()
            v = read(r.path)
            box = v['data'] if 'monsters' in v.get('data', {}) else v
            box['monsters'] = [m for m in box['monsters'] if m['region'] not in (z, 'fog_harbor')]
            v['data']['serial'] = 1
            v['data'].pop('wild_days')
            write(r.path, v)
            g = restored(r.path).game.field
            self.assertFalse([e for e in g.respawn if e[1] == z])
            g.ensure_wild_day(z)
            self.assertEqual(POPULATION, len(g.local[z]))
            g.now += 60
            for _ in range(600):
                g.tick(.1)
            self.assertLessEqual(len(g.local[z]), POPULATION)
            self.assertEqual(len(g.wild), sum(len(group) for group in g.local))

    def test_empty_map_stays_empty_until_next_day_after_reload(self):
        from activities.life import HOUR
        from field.population import POPULATION
        z = Z('ranch')
        with tempfile.TemporaryDirectory() as folder:
            r = room(folder)
            f = r.game.field
            for m in list(f.local[z].values()):
                f.take(m)
            r.save()
            g = restored(r.path).game.field
            g.ensure_wild_day(z)
            self.assertFalse(g.local[z])
            g.life.offset += 24*HOUR
            g.ensure_wild_day(z)
            self.assertEqual(POPULATION, len(g.local[z]))


class LongerDays(unittest.TestCase):
    def test_a_save_of_the_short_days_goes_on_at_its_hour(self):
        import gzip
        import json
        from activities.life import HOUR
        with tempfile.TemporaryDirectory() as folder:
            r = room(folder)
            f = r.game.field
            f.life.offset = (3*24+15)*HOUR-f.now
            r.save()
            g = restored(r.path).game.field
            self.assertEqual((3, 15), (g.life.day(g.now), round(g.life.hour(g.now), 3)))
            v = json.loads(gzip.decompress(r.path.read_bytes()))
            del v['hour']
            v['life']['offset'] = (3*24+15)*20-v['data']['now']
            v['life']['deals'] = [{'room.bakery': 1}, {}]  # a day counted the short way
            r.path.write_bytes(gzip.compress(json.dumps(v).encode()))
            g = restored(r.path).game.field
            self.assertEqual((3, 15), (g.life.day(g.now), round(g.life.hour(g.now), 3)))
            self.assertEqual([{}, {}], g.life.deals)
            g.life.deals[0]['room.bakery'] = 7
            r.game.field = g
            r.save()
            self.assertEqual(7, restored(r.path).game.field.life.deals[0]['room.bakery'], 'a new save keeps it')


class Tries(unittest.TestCase):
    def test_easing_after_losses_survives_a_restart(self):
        with tempfile.TemporaryDirectory() as folder:
            r = room(folder)
            f = r.game.field
            f.tries['tide'] = 2
            f.n_losses = 3
            r.save()
            back = restored(r.path).game.field
            self.assertEqual({'tide': 2, 'north_bird': 3}, back.tries)
            self.assertEqual(3, back.n_losses)

    def test_old_or_broken_saves_start_from_zero(self):
        with tempfile.TemporaryDirectory() as folder:
            r = room(folder)
            r.save()
            v = read(r.path)
            for bad in (None, [], 'x', {'tide': 'many', 'wind': -1}):
                v['data']['tries'] = bad
                write(r.path, v)
                self.assertEqual({}, restored(r.path).game.field.tries)
            del v['data']['tries']
            write(r.path, v)
            self.assertEqual({}, restored(r.path).game.field.tries)


class BeforeTheNewStory(unittest.TestCase):
    def test_the_old_file_is_kept_once(self):
        with tempfile.TemporaryDirectory() as folder:
            r = room(folder)
            r.save()
            backup = r.path.with_name(r.path.name+'.story.bak')
            restored(r.path)
            self.assertFalse(backup.exists(), '新存档不用备份')
            v = read(r.path)
            del v['data']['tries']
            write(r.path, v)
            raw = r.path.read_bytes()
            restored(r.path)
            self.assertEqual(raw, backup.read_bytes())
            v['data']['now'] += 5
            write(r.path, v)
            restored(r.path)
            self.assertEqual(raw, backup.read_bytes(), '只留最早的那一份')

    def test_a_full_disk_does_not_leave_half_a_backup(self):
        with tempfile.TemporaryDirectory() as folder:
            r = room(folder)
            r.save()
            backup = r.path.with_name(r.path.name+'.story.bak')
            v = read(r.path)
            del v['data']['tries']
            write(r.path, v)
            raw, whole = r.path.read_bytes(), Path.write_bytes

            def full(path, data):
                whole(path, data[:10])
                raise OSError('No space left on device')
            with mock.patch.object(Path, 'write_bytes', full), self.assertLogs(level='ERROR'):
                self.assertIsNotNone(restored(r.path).game.field)
            self.assertFalse(list(r.path.parent.glob('*.bak*')), '残缺的不留下')
            restored(r.path)
            self.assertEqual(raw, backup.read_bytes(), '下次读档补上')

    def test_the_badger_from_the_removed_hollow_keeps_its_bond(self):
        from battle.encounter import member
        with tempfile.TemporaryDirectory() as folder:
            r = room(folder)
            f = r.game.field
            for bond in ('hollow', None):
                m = dict(member('hollowbadger', 10, Z('maple_wood')), form='cragbadger')
                if bond:
                    m['bond'] = bond
                f.books[0 if bond else 1].append(m)
                f.seen[0 if bond else 1]['caught:hollow'] = True
            r.save()
            f = restored(r.path).game.field
            for book in f.books:
                self.assertEqual('hollow', book[-1].get('bond'))


class RunRemoved(unittest.TestCase):
    def test_old_save_with_run_on_loads_walking(self):
        """"Always run" was removed: run=True in an old save is off after loading, and the server
        walks at the normal pace.
        """
        with tempfile.TemporaryDirectory() as folder:
            r = room(folder)
            for p in r.game.field.players:
                p['run'] = True
            r.save()
            back = restored(r.path)
            self.assertEqual([False, False], [p['run'] for p in back.game.field.players])


class Codec(unittest.TestCase):
    def test_saves_store_region_ids(self):
        with tempfile.TemporaryDirectory() as folder:
            r = room(folder)
            r.game.field.players[0].update(region=Z('room.lab'), pos=center(5, 6))
            r.save()
            v = read(r.path)
            self.assertEqual(saves.VERSION, v['version'])
            self.assertEqual('room.lab', v['players'][0]['region'])
            self.assertTrue(all(isinstance(m['region'], str) for m in v['monsters']))
            self.assertTrue(all(isinstance(b['area'], str) for book in v['data']['books']
                                for b in book))
            self.assertEqual([['tide_town'], ['tide_town']], v['signs'])

    def test_v1_table_is_frozen(self):
        # The meaning of v1 indexes is fixed in rooms/saves.py. The current region table has to
        # start the same way (append only).
        self.assertEqual(22, len(saves.V1_REGIONS))
        self.assertEqual(list(saves.V1_REGIONS[:12]), REGION_IDS[:12])
        self.assertEqual(list(saves.V1_REGIONS[12:]), REGION_IDS[OUTDOORS:OUTDOORS+10])

    def test_encode_does_not_touch_live_state(self):
        with tempfile.TemporaryDirectory() as folder:
            r = room(folder)
            f = r.game.field
            saves.snapshot(r)
            self.assertTrue(all(type(m['region']) is int for m in f.wild.values()))
            self.assertTrue(all(type(p['region']) is int for p in f.players))
            self.assertTrue(all(type(b['area']) is int for book in f.books for b in book))

    def test_wild_partner_under_a_new_cottage_steps_outside(self):
        with tempfile.TemporaryDirectory() as folder:
            r = room(folder)
            f = r.game.field
            ranch = Z('ranch')
            m = next(m for m in f.wild.values() if m['region'] == ranch)
            m.update(pos=center(10, 19), home=center(10, 19))  # the wool shed stands here
            self.assertFalse(clear(m['pos'], ranch))
            saves.checkpoint(r)
            back = restored(r.path).game.field.wild[m['id']]
            self.assertTrue(clear(back['pos'], ranch))
            self.assertTrue(clear(back['home'], ranch))


if __name__ == '__main__':
    unittest.main()
