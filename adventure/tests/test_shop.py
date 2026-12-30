"""Shops: shelves, unlocking by badges, daily offers, effects of items, clothes (wardrobe) and old
saves.
"""
import gzip
import json
import re
import subprocess
import tempfile
import unittest
from pathlib import Path

from activities import shop
from activities.life import GOODS, HOUR, ITEMS, PASSAGES
from battle.encounter import member
from creatures.field_data import unit
from field.catalog import WORLD
from field.wild import Field
from rooms import saves
from rooms.room import Room
from world.regions import OUTDOORS, ROOM_POS, SITES, Z, ZONES, center, counter_cell, keeper_cell


def field(seed=7):
    f = Field([dict(partner=0), dict(partner=1)], False, seed=seed)
    f.sky = '晴'
    return f


def wild_zone():
    """A wild zone that is not a town."""
    return next(z for z in range(OUTDOORS) if z != Z('tide_town') and not ZONES[z].get('town') and SITES[z])


def at_counter(f, room, i=0):
    n = ROOM_POS[room]
    f.players[i].update(region=n+OUTDOORS, pos=center(*counter_cell(n+OUTDOORS)))
    f.life.speak(f, i, n, True)
    return f.life.talk[i]


def buy(f, item, i=0, tag=''):
    panel = f.life.talk[i]
    slot = next(k for k, row in enumerate(panel['offers']) if row[0] == item and row[3] == tag)
    f.act(i, 'buy', [panel['id'], slot])
    return f.life.talk[i]['message']


def win_badges(f, n, i=0):
    from world.places import SPOTS
    for k in [k for k, s in SPOTS.items() if s.get('badge')][:n]:
        f.seen[i][k] = '胜利'


def target(f, i=0, level=2, rank=0):
    """Put a wild partner beside the player that a ball can catch directly (the lead partner is 8
    levels higher).
    """
    z = wild_zone()
    p = f.players[i]
    p.update(region=z, pos=list(SITES[z][0]))
    f.books[i][p['slot']] = member(f.books[i][p['slot']]['key'], 10, z, cap=30)
    m = f.spawn(z, [p['pos'][0]+30, p['pos'][1]])
    m.update(level=level, rank=rank, wary=0, down=0, face=0)
    return m


class GearEffects(unittest.TestCase):
    def equip(self,f,slot,key):
        f.life.wardrobe[0].append(key)
        f.act(0,'use',['outfit',key] if slot=='outfit' else ['accessory',slot,key])

    def test_capture_speed_and_fishing(self):
        f=field()
        self.equip(f,'hand','star_wand')
        self.equip(f,'head','heart_glasses')
        self.assertEqual(8,shop.ball_bonus(f,0,False))
        self.equip(f,'outfit','explorer')
        self.equip(f,'back','red_cape')
        self.assertEqual(1.15,shop.equipped(f,0,'speed',1))
        self.equip(f,'outfit','fisher')
        f.life.bags[0]['bait']=1
        f.life.cast(f,0,Z('tide_town'),0,0)
        self.assertTrue(f.life.lines[0]['bait'])
        self.assertEqual(1,f.life.bags[0]['bait'])
        self.assertEqual(1,f.life.saved_bags()[0]['bait'])

    def test_equipped_sword_and_wings_enable_field_abilities(self):
        from activities.skills import BY_ID
        f=field()
        obstacle=BY_ID[18]
        f.players[0].update(region=obstacle['z'],pos=center(52,6))
        f.players[1].update(region=obstacle['z'],pos=center(53,6))  # beside them: comes along
        f.books[0][0]=member('squirtle',1,obstacle['z'])
        self.assertIsNone(f.skill_user(0,'cut'))
        self.equip(f,'hand','silver_sword')
        f.use_skill(0,obstacle['id'])
        self.assertTrue(f.is_open(obstacle))
        f.signs[0].add(Z('ranch'))
        f.act(0,'fly',Z('ranch'))
        self.assertEqual(obstacle['z'],f.players[0]['region'])
        self.equip(f,'back','angel_wings')
        self.assertTrue(f.view(0)['canFly'])
        f.act(0,'fly',Z('ranch'))
        self.assertEqual([Z('ranch')]*2,[p['region'] for p in f.players])
        f.act(0,'use',['accessory','back',''])
        self.assertFalse(f.view(0)['canFly'])


class Catalogue(unittest.TestCase):
    def test_badge_gates_match_on_every_shelf_and_special(self):
        # Daily offers and the boatyard of the harbour may not sell experience snacks, tonics or
        # compasses earlier than the normal shelves. The harbour can be reached without a badge
        # (test_chapter4_world.test_reachable_without_other_chapters), so the boatyard has to
        # check as well.
        floor = {'snack': 1, 'tonic': 2, 'compass': 1}
        rooms = set(shop.EXTRA) | set(shop.SPECIALS)
        for room in rooms:
            items = {r[0] for r in shop.EXTRA.get(room, ())} | {r[0] for r in shop.SPECIALS.get(room, ())}
            for item in items & set(floor):
                self.assertGreaterEqual(shop.need_of(room, item), floor[item], (room, item))
        # The general rule: an offer requires no less than the lowest requirement of the item on
        # any shelf.
        for room, rows in shop.SPECIALS.items():
            for item, *_ in rows:
                regular = [r[3] for rr in shop.EXTRA.values() for r in rr if r[0] == item]
                if regular:
                    self.assertGreaterEqual(shop.need_of(room, item), min(regular), (room, item))

    def test_shipwright_snack_needs_a_badge(self):
        f = field()
        f.life.coins[0] = 500
        panel = at_counter(f, 'room.shipwright')
        snack = next(row for row in panel['offers'] if row[0] == 'snack')
        f.act(0, 'buy', [panel['id'], panel['offers'].index(snack)])
        self.assertNotIn('snack', {k for k, v in f.life.bags[0].items() if v})
        win_badges(f, 1)
        at_counter(f, 'room.shipwright')
        self.assertIn('+1', buy(f, 'snack'))

    def test_every_item_does_something_and_is_sold(self):
        sold = {row[0] for rows in shop.EXTRA.values() for row in rows}
        sold |= {row[0] for rows in shop.SPECIALS.values() for row in rows}
        # Only given, never sold: the potions of the Sprout Biotech check-up and the headwear of
        # the stamp card. The skewer comes from the stall of Tide Town, the lunch from the gym of Maple Bridge.
        self.assertFalse({'salve', 'maple_crown', 'skewer', 'lunch'} & sold)
        sold |= {'salve', 'maple_crown', 'skewer', 'lunch'}
        for key in shop.SHOP_ITEMS:
            self.assertIn(key, ITEMS)
            self.assertIn(key, sold)
            self.assertIn(key, set(shop.BALL_KINDS) | set(shop.DURATION) | {'snack', 'skewer', 'lunch'})
        for key in shop.OUTFITS:
            self.assertIn(key, sold)
        self.assertEqual(shop.OUTFITS, WORLD['outfits'])
        self.assertGreaterEqual(len(ITEMS), 8)
        # Every shop has its own goods: the added rows all differ.
        shelves = [tuple(sorted(r[0] for r in rows)) for rows in shop.EXTRA.values()]
        self.assertEqual(len(shelves), len(set(shelves)))

    def test_town_shops_keep_regular_stock_and_specials_in_their_categories(self):
        categories = {
            'room.lab': set(shop.BALL_KINDS),
            'room.photo_studio': set(shop.OUTFITS),
            'room.tackle_shop': {'bait','compass'},
            'room.bakery': {'bread','snack','tonic'},
        }
        f = field()
        for room, allowed in categories.items():
            panel = at_counter(f, room)
            actual = {row[0] for row in panel['offers']}
            self.assertTrue(actual)
            self.assertTrue(actual <= allowed, (room, actual - allowed))
            self.assertTrue({row[0] for row in shop.SPECIALS[room]} <= allowed)

    def test_base_rows_stay_first(self):
        f = field()
        for n, rows in GOODS.items():
            offers = shop.offers(f.life, f, 0, n, rows)
            self.assertEqual([list(r)+['', 0] for r in rows], offers[:len(rows)])
            self.assertEqual('special', offers[-1][3])

    def test_nothing_is_listed_at_two_prices(self):
        f = field()
        for n, rows in GOODS.items():
            for day in range(12):
                f.now = day*24*HOUR  # the shops count from here
                shelf = [tuple(r[:2]) for r in shop.offers(f.life, f, 0, n, rows)]
                extra = {row[:2] for row in shop.EXTRA.get(shop.REGION_IDS[shop.OUTDOORS+n], ())}
                self.assertFalse([one for one in extra if shelf.count(one) > 1])
        # Once the cheap one is sold, it is there at the usual price.
        n = ROOM_POS['room.tackle_shop']
        while shop.offers(f.life, f, 0, n, GOODS[n])[-1][0] != 'compass':
            f.now += 24*HOUR
        f.life.deals[0]['room.tackle_shop'] = shop.day(f.life, f.now)
        self.assertEqual(['', 'special'], [r[3] for r in shop.offers(f.life, f, 0, n, GOODS[n]) if r[0] == 'compass'])

    def test_new_counters_are_in_rooms_without_residents(self):
        for room in shop.COUNTERS:
            self.assertIn(ROOM_POS[room], GOODS)
            f = field()
            f.players[0].update(region=ROOM_POS[room]+OUTDOORS, pos=center(5, 7))
            f.act(0, 'interact', 'counter')
            for _ in range(300):
                if not f.walk_to[0]:
                    break
                f.tick(.075)
            panel = f.life.talk[0]
            self.assertTrue(panel and panel['counter'] and panel['offers'])


class Keepers(unittest.TestCase):
    """The owner is outside by day and a helper stands at the counter; the helper leaves when the
    owner returns.
    """
    def test_someone_minds_the_shop_by_day(self):
        from activities.life import KEEPERS
        from world.regions import clear
        for n, who in KEEPERS.items():
            self.assertIn(n, GOODS)
            self.assertTrue(clear(center(*keeper_cell(n+OUTDOORS)), n+OUTDOORS), who[0])
        panel = at_counter(field(), 'room.lab')
        self.assertEqual('豆丁', panel['name'])
        self.assertTrue(panel['counter'] and panel['offers'])

    def test_the_helper_goes_home_when_the_owner_is_back(self):
        f = field()
        n = ROOM_POS['room.lab']
        f.players[0].update(region=n+OUTDOORS, pos=center(5, 7))
        self.assertEqual('豆丁', f.life.view(f, 0)['keeper'][0])
        f.life.gather(f.now, True)
        self.assertIsNone(f.life.view(f, 0)['keeper'])
        self.assertEqual('枫婆婆', f.life.keeper(ROOM_POS['room.maple_bakery'])[0])


class Buying(unittest.TestCase):
    def test_coins_limits_and_unlocks(self):
        f = field()
        f.life.coins[0] = 500
        at_counter(f, 'room.herbalist')
        for _ in range(5):
            buy(f, 'charm')
        self.assertEqual(5, f.life.bags[0]['charm'])
        self.assertEqual(500-5*14, f.life.coins[0])
        self.assertIn('最多带 5 个', buy(f, 'charm'))
        self.assertEqual(500-5*14, f.life.coins[0])
        # Moonlight incense needs 2 badges.
        self.assertIn('2 枚徽章', buy(f, 'lure'))
        self.assertNotIn('lure', f.life.bags[0])
        win_badges(f, 2)
        self.assertIn('+1', buy(f, 'lure'))
        f.life.coins[0] = 3
        self.assertEqual('零钱不够了。', buy(f, 'lure'))
        self.assertEqual(1, f.life.bags[0]['lure'])
        # The other trainer's money and bag are not touched.
        self.assertEqual(30, f.life.coins[1])
        self.assertNotIn('charm', f.life.bags[1])

    def test_forged_slots_and_stale_tickets(self):
        f = field()
        panel = at_counter(f, 'room.shipwright')
        ticket = panel['id']
        for v in ([ticket, len(panel['offers'])], [ticket, -1], [ticket, '0'], [ticket+1, 0], [ticket, 0, 1]):
            f.act(0, 'buy', v)
        self.assertEqual(30, f.life.coins[0])
        self.assertEqual(ticket, f.life.talk[0]['id'])

    def test_holding_day_refuses_every_ball(self):
        f = field()
        f.ch4_holding = lambda i: True
        f.life.coins[0] = 100
        at_counter(f, 'room.homing_hall')
        from stories.chapter4 import SHOP_HOLDING
        for item in ('balls', 'ball_feather', 'ball_night', 'ball_dream'):
            self.assertEqual(SHOP_HOLDING, buy(f, item))
        self.assertEqual(100, f.life.coins[0])
        self.assertIn('+1', buy(f, 'charm'))

    def test_daily_special_rotates_deterministically(self):
        rooms = list(shop.SPECIALS)
        week = {r: [shop.special(r, d) for d in range(14)] for r in rooms}
        self.assertEqual(week, {r: [shop.special(r, d) for d in range(14)] for r in rooms})
        for r in rooms:
            self.assertGreater(len(set(week[r])), 1, r)
            for item, qty, cost in week[r]:
                base = next(c for k, q, c in shop.SPECIALS[r] if k == item)
                self.assertEqual(round(base*shop.SPECIAL_RATE), cost)

    def test_special_once_per_day_as_game_time_passes(self):
        f = field()
        f.life.coins[0] = 1000
        win_badges(f, 6)
        room = 'room.bakery'
        seen = set()
        for _ in range(8):
            d = shop.day(f.life, f.now)
            item = shop.special(room, d)[0]
            seen.add(item)
            at_counter(f, room)
            f.life.wardrobe[0].clear()
            f.life.bags[0].pop(item, None)
            self.assertIn('金币', buy(f, item, tag='special'))
            f.life.wardrobe[0].clear()
            f.life.bags[0].pop(item, None)
            self.assertIn('今天的特价已经买过了', buy(f, item, tag='special'))
            f.act(0, 'bye', None)
            f.now += 24*HOUR
            self.assertEqual(d+1, shop.day(f.life, f.now))
        self.assertGreater(len(seen), 1)

    def test_resting_never_refreshes_or_rebuys_the_special(self):
        """"Sleep until morning" and "wait until night" do not advance the game day, so the offer
        stays and cannot be bought twice.
        """
        f = field()
        f.solo = True
        f.life.coins[0] = 5000
        win_badges(f, 6)
        room = 'room.bakery'
        d = shop.day(f.life, f.now)
        deal = shop.special(room, d)
        at_counter(f, room)
        self.assertIn('金币', buy(f, deal[0], tag='special'))
        coins = f.life.coins[0]
        for n in range(20):
            f.act(0, 'bye', None)
            f.act(0, 'rest', 8 if n % 2 == 0 else 20)
            self.assertEqual(d, shop.day(f.life, f.now))
            panel = at_counter(f, room)
            self.assertEqual(deal, tuple(panel['offers'][-1][:3]))
            f.life.wardrobe[0].clear()
            f.life.bags[0].pop(deal[0], None)
            self.assertIn('今天的特价已经买过了', buy(f, deal[0], tag='special'))
        self.assertEqual(coins, f.life.coins[0])

    def test_day_never_goes_backwards(self):
        """Sleeping after two natural days does not turn the day back, so yesterday's offer cannot
        be bought again.
        """
        f = field()
        f.solo = True
        days = []
        for step in range(6):
            f.now += 24*HOUR*(step % 2) + 3*HOUR
            days.append(shop.day(f.life, f.now))
            f.act(0, 'rest', 8 if step % 2 else 20)
            days.append(shop.day(f.life, f.now))
        self.assertEqual(days, sorted(days))
        self.assertGreaterEqual(days[-1], 3)

    def test_special_that_changed_is_refused(self):
        f = field()
        f.life.coins[0] = 1000
        panel = at_counter(f, 'room.lab')
        slot = len(panel['offers'])-1
        f.now += 24*HOUR
        while shop.special('room.lab', shop.day(f.life, f.now)) == tuple(panel['offers'][slot][:3]):
            f.now += 24*HOUR
        f.act(0, 'buy', [panel['id'], slot])
        self.assertIn('特价换了', f.life.talk[0]['message'])
        self.assertEqual(1000, f.life.coins[0])
        # The panel already shows the new offer, which can be bought as usual.
        self.assertEqual(shop.special('room.lab', shop.day(f.life, f.now)), tuple(f.life.talk[0]['offers'][slot][:3]))


class Balls(unittest.TestCase):
    def test_bonus_applies_only_when_the_ball_is_picked_and_owned(self):
        f = field()
        m = target(f)
        plain = f.capture(0, m).rate
        bag = f.life.bags[0]
        f.act(0, 'use', ['ball', 'ball_feather'])
        self.assertEqual('ball_feather', bag['ballPick'])
        self.assertEqual(plain, f.capture(0, m).rate)  # none left: use a normal ball as before
        bag['ball_feather'] = 2
        self.assertEqual(plain+12, f.capture(0, m).rate)
        self.assertEqual('ball_feather', f.view(0)['ball'])
        for bad in (['ball', 'great'], ['ball', 3], ['ball'], ['ball', 'charm']):
            f.act(0, 'use', bad)
        self.assertEqual('ball_feather', bag['ballPick'])
        balls = bag['balls']
        f.act(0, 'throw', m['id'])
        self.assertEqual((1, balls), (bag['ball_feather'], bag['balls']))

    def test_night_and_dream_balls(self):
        f = field()
        m = target(f)
        plain = f.capture(0, m).rate
        bag = f.life.bags[0]
        bag.update(ball_night=1, ball_dream=1, ballPick='ball_night')
        f.life.offset = 12*HOUR-f.now
        self.assertEqual(plain, f.capture(0, m).rate)
        f.life.offset = 22*HOUR-f.now
        self.assertEqual(plain+20, f.capture(0, m).rate)
        bag['ballPick'] = 'ball_dream'
        self.assertEqual(plain, f.capture(0, m).rate)
        m.update(down=f.now+20, down_by=0)
        f.life.bags[0]['ballPick'] = 'balls'
        down = f.capture(0, m).rate
        f.life.bags[0]['ballPick'] = 'ball_dream'
        self.assertEqual(min(95, down+20), f.capture(0, m).rate)

    def test_caps_still_hold(self):
        f = field()
        m = target(f)
        m.update(down=f.now+20, down_by=0, rank=0, level=1)
        f.life.bags[0].update(ball_crown=1, ballPick='ball_crown')
        self.assertLessEqual(f.capture(0, m).rate, 95)
        m.update(down=0)
        self.assertLessEqual(f.capture(0, m).rate, 85)
        # When a direct throw is not possible (alert, rare, no advantage), a better ball still
        # gives 0.
        m['wary'] = 1
        self.assertEqual(0, f.capture(0, m).rate)

    def test_falls_back_to_regular_balls(self):
        f = field()
        m = target(f)
        bag = f.life.bags[0]
        bag.update(ballPick='ball_night', ball_night=0, balls=3)
        f.act(0, 'throw', m['id'])
        self.assertEqual(2, bag['balls'])

    def test_last_ball_advances_to_next_owned_and_persists_pick(self):
        f = field()
        m = target(f)
        bag = f.life.bags[0]
        bag.update(balls=0, ball_feather=1, ball_night=0, ball_dream=2, ballPick='ball_feather')
        f.act(0, 'throw', m['id'])
        self.assertEqual(0, bag['ball_feather'])
        self.assertEqual('ball_dream', bag['ballPick'])
        self.assertEqual('ball_dream', f.view(0)['ball'])
        bag['ball_feather'] = 1
        self.assertEqual('ball_dream', shop.ball_kind(f.life, 0))
        bag['ball_dream'] = 0
        self.assertEqual('ball_feather', shop.ball_kind(f.life, 0))
        bag['ball_feather'] = 0
        self.assertEqual('balls', shop.ball_kind(f.life, 0))


class Effects(unittest.TestCase):
    def test_charm_keeps_aggressive_creatures_away_then_wears_off(self):
        f = field()
        m = target(f)
        f.grace[0] = f.cooldown[0] = 0
        f.life.bags[0]['charm'] = 1
        f.act(0, 'use', ['use', 'charm'])
        self.assertEqual(0, f.life.bags[0]['charm'])
        self.assertEqual([['charm', 180]], f.view(0)['effects'])
        f.engage(0, m)
        self.assertIsNone(f.fights[0])
        f.life.bags[0]['charm'] = 1
        f.act(0, 'use', ['use', 'charm'])  # still active: no second one is used up
        self.assertEqual(1, f.life.bags[0]['charm'])
        f.now += 181
        self.assertEqual([], f.view(0)['effects'])
        f.engage(0, m)
        self.assertIsNotNone(f.fights[0])

    def test_tonic_boosts_the_next_wild_battle_once(self):
        f = field()
        m = target(f)
        f.life.bags[0]['tonic'] = 1
        f.act(0, 'use', ['use', 'tonic'])
        lead = f.books[0][f.players[0]['slot']]
        f.start(0, m)
        spec = f.fights[0].game.spec
        self.assertAlmostEqual(unit(lead)['mult']*1.1, spec['field'][0]['mult'], 5)
        self.assertAlmostEqual(unit(lead)['mult']*1.1, spec['parties'][0][0]['mult'], 5)
        self.assertEqual(unit(m, .75)['mult'], spec['field'][1]['mult'])
        self.assertNotIn('tonic', f.life.effects[0])
        f.finish(0, 'retreat')
        m2 = target(f)
        f.start(0, m2)
        self.assertAlmostEqual(unit(lead)['mult'], f.fights[0].game.spec['field'][0]['mult'], 5)

    def test_tonic_boosts_every_party_member(self):
        """The fighting rice ball is +10% for the whole team. referee.gd starts each partner with
        the mult of its own entry in parties, so reserves are multiplied by 1.1 as well, on top
        of their own factor; the wild side is unchanged.
        """
        f = field()
        m = target(f)
        f.add_mon(0, member('pichu', 4, wild_zone()))
        f.add_mon(0, member('magikarp', 7, wild_zone()))
        f.life.bags[0]['tonic'] = 1
        f.act(0, 'use', ['use', 'tonic'])
        f.start(0, m)
        spec = f.fights[0].game.spec
        slots = f.fights[0].slots
        self.assertEqual(3, len(spec['parties'][0]))
        for n, u in zip(slots, spec['parties'][0]):
            self.assertAlmostEqual(unit(f.books[0][n])['mult']*1.1, u['mult'], 5)
            self.assertEqual(unit(f.books[0][n])['level'], u['level'])
        self.assertEqual(unit(m, .75)['mult'], spec['parties'][1][0]['mult'])

    def test_tonic_expires_unused(self):
        f = field()
        f.life.bags[0]['tonic'] = 1
        f.act(0, 'use', ['use', 'tonic'])
        f.now += 601
        m = target(f)
        f.start(0, m)
        self.assertFalse(getattr(f.fights[0], 'tonic', False))

    def test_a_skewer_is_shared_and_makes_quick(self):
        f = field()
        self.assertNotIn('skewer', f.life.bags[0])  # an older save has none
        f.act(0, 'use', ['use', 'skewer'])
        self.assertEqual([0, 0], f.life.sprint)
        f.life.bags[0]['skewer'] = 2
        f.act(0, 'use', ['use', 'skewer'])
        self.assertEqual([shop.SKEWER+f.now]*2, f.life.sprint)
        f.act(0, 'use', ['use', 'skewer'])  # not while it still works
        self.assertEqual(1, f.life.bags[0]['skewer'])

    def test_a_lunch_for_two(self):
        f = field()
        f.life.bags[0]['lunch'] = 1
        f.act(0, 'use', ['use', 'lunch'])
        self.assertEqual([240+f.now]*2, f.life.sprint)
        self.assertEqual(0, f.life.bags[0]['lunch'])
        self.assertIn('另一份便当', str(f.notices[1]))

    def test_snack_gives_xp_up_to_one_level_and_respects_the_cap(self):
        f = field()
        bag = f.life.bags[0]
        bag['snack'] = 3
        before = f.books[0][0]
        f.act(0, 'use', ['use', 'snack', 0])
        after = f.books[0][0]
        self.assertGreater(after['xp'], before['xp'])
        self.assertLessEqual(after['level'], before['level']+1)
        self.assertEqual(2, bag['snack'])
        for bad in (['use', 'snack', 5], ['use', 'snack', '0'], ['use', 'snack', -1], ['use', 'snack'], ['use', 'snack', True]):
            f.act(0, 'use', bad)
        self.assertEqual(2, bag['snack'])
        cap = f.level_cap(0)
        f.books[0][0] = member(before['key'], cap, f.players[0]['region'], cap=cap)
        f.act(0, 'use', ['use', 'snack', 0])
        self.assertEqual(2, bag['snack'])
        self.assertEqual(cap, f.books[0][0]['level'])
        self.assertIn('等级上限', f.view(0)['notice'][1])

    def test_lure_draws_a_less_common_creature_nearby(self):
        f = field()
        z = wild_zone()
        f.players[0].update(region=z, pos=list(SITES[z][len(SITES[z])//2]))
        f.life.bags[0]['lure'] = 2
        before = set(f.local[z])
        # The scent does not always attract something (then nothing is used up): move on to a try
        # that does.
        for _ in range(6):
            f.act(0, 'use', ['use', 'lure'])
            if set(f.local[z]) != before:
                break
            self.assertEqual(2, f.life.bags[0]['lure'])
        new = [f.local[z][k] for k in set(f.local[z])-before]
        self.assertEqual(1, len(new))
        self.assertTrue(2 <= new[0]['rank'] <= 4)
        self.assertTrue(new[0]['lured'])
        import math
        self.assertLessEqual(math.dist(new[0]['pos'], f.players[0]['pos']), 211)
        self.assertEqual(1, f.life.bags[0]['lure'])
        f.act(0, 'use', ['use', 'lure'])  # cooling down
        self.assertEqual(1, f.life.bags[0]['lure'])
        f.now += 121
        f.players[0].update(region=Z('tide_town'))
        f.act(0, 'use', ['use', 'lure'])  # not in a town
        self.assertEqual(1, f.life.bags[0]['lure'])

    def test_lure_keeps_clear_of_battle_cells(self):
        """Moonlight incense never brings a partner within spacing.CLEAR cells of a battle place,
        as in normal spawning (spacing.battle_cells).
        """
        from unittest.mock import patch
        from world.regions import cell
        from field import spacing
        f = field()
        z = wild_zone()
        f.players[0].update(region=z, pos=list(SITES[z][len(SITES[z])//2]))
        # Pretend the player stands on a battle place: whoever comes has to be more than CLEAR
        # cells away.
        fight = cell(f.players[0]['pos'])
        got = 0
        with patch.object(spacing, 'battle_cells', lambda zone: frozenset({fight}) if zone == z else frozenset()):
            for _ in range(10):
                f.life.bags[0]['lure'] = 1
                f.life.effects[0].pop('lure', None)
                before = set(f.local[z])
                f.act(0, 'use', ['use', 'lure'])
                for k in set(f.local[z])-before:
                    q = cell(f.local[z][k]['pos'])
                    self.assertGreater(max(abs(q[0]-fight[0]), abs(q[1]-fight[1])), spacing.CLEAR)
                    f.take(f.local[z][k])
                    got += 1
        self.assertGreater(got, 0)

    def test_lure_skips_ambushers_and_rain_pichu(self):
        """Moonlight incense attracts no ambushing species (60 tries in the evergreen forest bring
        no Scyther), and in the rain no Pichu in zones where they take shelter.
        """
        f = field()
        z = Z('evergreen_wood')
        self.assertEqual('scyther', ZONES[z]['ambusher'])
        f.players[0].update(region=z, pos=list(SITES[z][len(SITES[z])//2]))
        keys = []
        for _ in range(60):
            f.life.bags[0]['lure'] = 1
            f.life.effects[0].pop('lure', None)
            before = set(f.local[z])
            f.act(0, 'use', ['use', 'lure'])
            for k in set(f.local[z])-before:
                keys.append(f.local[z][k]['key'])
                f.take(f.local[z][k])
        self.assertTrue(keys)
        self.assertNotIn('scyther', keys)
        z = Z('windmill_meadow')
        self.assertFalse(ZONES[z].get('rain_pichu'))
        self.assertTrue(ZONES[Z('tide_town')].get('rain_pichu'))
        f.sky = '小雨'
        f.players[0].update(region=z, pos=list(SITES[z][len(SITES[z])//2]))
        keys = []
        for _ in range(40):
            f.life.bags[0]['lure'] = 1
            f.life.effects[0].pop('lure', None)
            before = set(f.local[z])
            f.act(0, 'use', ['use', 'lure'])
            for k in set(f.local[z])-before:
                keys.append(f.local[z][k]['key'])
                f.take(f.local[z][k])
        self.assertTrue(keys)
        self.assertNotIn('pichu', keys)

    def test_lure_gives_up_after_eight_draws(self):
        """At most 8 draws. If none fits, no incense is used, every draw is taken back, and the
        number in the zone stays the same.
        """
        f = field()
        z = wild_zone()
        f.players[0].update(region=z, pos=list(SITES[z][len(SITES[z])//2]))
        f.life.bags[0]['lure'] = 1
        base = len(f.local[z])
        calls = []
        real = f.spawn

        def common(zone, spot, key=None):
            m = real(zone, spot, key)
            m['rank'] = 0
            calls.append(m['id'])
            return m
        f.spawn = common
        f.act(0, 'use', ['use', 'lure'])
        self.assertEqual(8, shop.LURE_TRIES)
        self.assertEqual(8, len(calls))
        self.assertEqual(1, f.life.bags[0]['lure'])
        self.assertEqual(base, len(f.local[z]))
        self.assertIn('什么也没来', f.view(0)['notice'][1])

    def test_compass_reveals_far_passages(self):
        f = field()
        name, a, b, dark = PASSAGES[0]
        f.players[0].update(region=a[0], pos=list(center(5, 5)))
        self.assertEqual([], f.view(0)['compass'])
        f.life.bags[0]['compass'] = 1
        f.act(0, 'use', ['use', 'compass'])
        self.assertIn(list(a[1:]), f.view(0)['compass'])
        f.life.found.add(0)
        self.assertNotIn(list(a[1:]), f.view(0)['compass'])

    def test_unknown_uses_are_ignored(self):
        f = field()
        bag = dict(f.life.bags[0])
        for v in (['use', 'balls'], ['use', 'charm', 1], ['use'], ['use', 7], [3], ['outfit'], 'charm', {'use': 'charm'}):
            f.act(0, 'use', v)
        self.assertEqual(bag, f.life.bags[0])


class Review(unittest.TestCase):
    def test_fuzzed_actions_never_raise(self):
        """use and buy ignore lists, dictionaries, None and huge numbers."""
        f = field()
        f.life.bags[0].update(charm=1, snack=1, lure=1, ball_feather=1)
        junk = [[], {}, None, True, 1.5, 10**30, -1, 'x', ['x'], {'a': 1}, [[]]]
        for verb in ('use', 'ball', 'outfit', 'autoBait', 'bread'):
            for x in junk:
                for v in ([verb, x], [verb, x, x], [verb, 'snack', x], [verb, 'lure', x], [x, verb]):
                    f.act(0, 'use', v)
        at_counter(f, 'room.lab')
        for x in junk:
            for v in (x, [x, 0], [f.life.talk[0]['id'], x], [x, x]):
                f.act(0, 'buy', v)
        self.assertEqual(1, f.life.bags[0]['charm'])

    def test_lured_creatures_leave_no_lasting_extra(self):
        """An attracted partner that was caught or ran away does not enter the refill queue, so
        the number in the zone returns to normal.
        """
        f = field()
        z = wild_zone()
        base = len(f.local[z])
        f.players[0].update(region=z, pos=list(SITES[z][len(SITES[z])//2]))
        for _ in range(4):
            f.life.bags[0]['lure'] = 1
            f.life.effects[0].pop('lure', None)
            before = set(f.local[z])
            for _ in range(6):
                f.act(0, 'use', ['use', 'lure'])
                if set(f.local[z]) != before:
                    break
            (k,) = set(f.local[z])-before
            m = f.local[z][k]
            f.take(m)
        self.assertEqual(base, len(f.local[z]))
        self.assertFalse([e for e in f.respawn if e[1] == z])

    def test_lure_follows_time_of_day_rules(self):
        """Used by day, moonlight incense brings no species that only appears at night or dusk."""
        zones = [z for z in range(OUTDOORS) if z != Z('tide_town') and not ZONES[z].get('town')
                 and (ZONES[z].get('night_key') or ZONES[z].get('dusk_key'))]
        self.assertTrue(zones)
        f = field()
        f.life.offset = 10*HOUR-f.now
        for z in zones:
            off = {ZONES[z].get('night_key'), ZONES[z].get('dusk_key')} - {None}
            f.players[0].update(region=z, pos=list(SITES[z][len(SITES[z])//2]))
            for _ in range(15):
                f.life.bags[0]['lure'] = 1
                f.life.effects[0].pop('lure', None)
                before = set(f.local[z])
                f.act(0, 'use', ['use', 'lure'])
                for k in set(f.local[z])-before:
                    self.assertNotIn(f.local[z][k]['key'], off)
                    f.take(f.local[z][k])

    def test_compass_hides_dark_passages_by_day(self):
        """The compass does not point by day at entrances that are only visible in the dark."""
        n = next(k for k, p in enumerate(PASSAGES) if p[3])
        name, a, b, dark = PASSAGES[n]
        f = field()
        f.players[0].update(region=a[0], pos=list(center(5, 5)))
        f.life.bags[0]['compass'] = 1
        f.act(0, 'use', ['use', 'compass'])
        f.life.offset = 12*HOUR-f.now
        self.assertNotIn(list(a[1:]), f.view(0)['compass'])
        f.life.offset = 22*HOUR-f.now
        self.assertIn(list(a[1:]), f.view(0)['compass'])


class Outfits(unittest.TestCase):
    def test_buy_once_equip_free_and_validate(self):
        f = field()
        f.life.coins[0] = 200
        at_counter(f, 'room.photo_studio')
        self.assertIn('换上了', buy(f, 'trainer'))
        self.assertEqual(140, f.life.coins[0])
        self.assertEqual('trainer', f.players[0]['outfit'])
        self.assertIn('已经在衣柜里', buy(f, 'trainer'))
        self.assertEqual(140, f.life.coins[0])
        for bad in (['outfit', 'wizard'], ['outfit', None], ['outfit', 1], ['outfit', 'trainer', 1], ['outfit', ['trainer']]):
            f.act(0, 'use', bad)
            self.assertEqual('trainer', f.players[0]['outfit'])
        f.act(0, 'use', ['outfit', ''])
        self.assertEqual('', f.players[0]['outfit'])
        f.act(0, 'use', ['outfit', 'trainer'])
        self.assertEqual('trainer', f.players[0]['outfit'])
        self.assertEqual(140, f.life.coins[0])
        # The other trainer can see it (the whole player state is sent) but cannot wear it.
        f.act(1, 'use', ['outfit', 'trainer'])
        self.assertNotIn('outfit', f.players[1])
        self.assertEqual(['trainer'], f.view(0)['wardrobe'])
        self.assertEqual([], f.view(1)['wardrobe'])

    def test_independent_cosmetic_slots(self):
        f = field()
        f.life.coins[0] = 500
        at_counter(f, 'room.photo_studio')
        for key in ('rose_dress','star_wand','round_shield','fairy_wings','flower_crown'):
            self.assertIn('换上了', buy(f,key))
        p=f.players[0]
        self.assertEqual('rose_dress',p['outfit'])
        self.assertEqual({'hand':'star_wand','offhand':'round_shield','back':'fairy_wings','head':'flower_crown'},p['accessories'])
        self.assertEqual(p['accessories'],f.view(0)['accessories'])
        coins=f.life.coins[0]
        for cmd in (['accessory','head','star_wand'],['accessory','hand','silver_sword'],
                    ['outfit','star_wand'],['accessory',[], 'flower_crown']):
            f.act(0,'use',cmd)
        self.assertEqual('star_wand',p['accessories']['hand'])
        self.assertEqual('rose_dress',p['outfit'])
        f.act(0,'use',['accessory','hand',''])
        self.assertNotIn('hand',p['accessories'])
        f.act(0,'use',['accessory','hand','star_wand'])
        f.act(1,'use',['accessory','hand','star_wand'])
        self.assertNotIn('accessories',f.players[1])
        self.assertEqual(coins,f.life.coins[0])
        shop.clean_save(f)
        self.assertEqual('fairy_wings',p['accessories']['back'])
        self.assertEqual('flower_crown',p['accessories']['head'])

    def test_retired_gear_is_refunded_once(self):
        f = field()
        f.life.coins[:] = [10, 20]
        f.life.wardrobe = [['wood_sword', 'wood_sword', 'cat_ears', 'red_cape'], ['moon_wand']]
        f.players[0]['accessories'] = {'hand': 'wood_sword', 'head': 'cat_ears', 'back': 'red_cape'}
        for _ in range(2):  # loading once more gives nothing back
            shop.clean_save(f)
            self.assertEqual([60, 65], f.life.coins)
            self.assertEqual([['red_cape'], []], f.life.wardrobe)
            self.assertEqual({'back': 'red_cape'}, f.players[0]['accessories'])
        for coins, want in (('x', [25, 0]), (None, [25, 0]), ([7], [32, 0]), ({}, [25, 0]), ([float('nan'), 3.0], [25, 3])):
            # a save with broken coins still loads
            f.life.coins, f.life.wardrobe = coins, [['wood_sword'], []]
            shop.clean_save(f)
            self.assertEqual(want, f.life.coins)
        for key in shop.RETIRED:
            self.assertNotIn(key, [row[0] for row in shop.EXTRA['room.photo_studio']])

    def test_wizard_needs_badges(self):
        f = field()
        f.life.coins[0] = 500
        at_counter(f, 'room.herbalist')
        self.assertIn('2 枚徽章', buy(f, 'wizard'))
        win_badges(f, 2)
        self.assertIn('换上了', buy(f, 'wizard'))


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


def restored(path):
    back = Room()
    back.path = path
    assert saves.restore(back, 'Alice')
    return back


class Saves(unittest.TestCase):
    def test_round_trip(self):
        with tempfile.TemporaryDirectory() as folder:
            r = room(folder)
            f = r.game.field
            f.life.coins[0] = 300
            at_counter(f, 'room.photo_studio')
            buy(f, 'baker')
            buy(f, 'star_wand')
            buy(f, 'fairy_wings')
            f.life.bags[0].update(charm=2, ball_feather=4, ballPick='ball_feather')
            f.life.effects[0]['charm'] = f.now+50
            f.life.deals[0]['room.bakery'] = 3
            saves.checkpoint(r)
            g = restored(r.path).game.field
            self.assertEqual('baker', g.players[0]['outfit'])
            self.assertEqual(['baker','star_wand','fairy_wings'], g.life.wardrobe[0])
            self.assertEqual({'hand':'star_wand','back':'fairy_wings'},g.players[0]['accessories'])
            self.assertEqual((2, 4, 'ball_feather'), (g.life.bags[0]['charm'], g.life.bags[0]['ball_feather'], g.life.bags[0]['ballPick']))
            self.assertEqual([['charm', 50]], g.life.view(g, 0)['effects'])
            self.assertEqual({'room.bakery': 3}, g.life.deals[0])

    def test_old_save_without_shop_fields(self):
        with tempfile.TemporaryDirectory() as folder:
            r = room(folder)
            saves.checkpoint(r)
            v = json.loads(gzip.decompress(r.path.read_bytes()))
            for k in ('effects', 'wardrobe', 'deals'):
                v['life'].pop(k)
            for p in v['players']:
                p.pop('outfit', None)
            r.path.write_bytes(gzip.compress(json.dumps(v).encode()))
            g = restored(r.path).game.field
            self.assertEqual(([{}, {}], [[], []], [{}, {}]), (g.life.effects, g.life.wardrobe, g.life.deals))
            self.assertNotIn('outfit', g.players[0])
            self.assertEqual([], g.view(0)['effects'])
            self.assertEqual(dict(balls=10, bait=0, bread=0, autoBait=True), g.life.bags[0])

    def test_corrupt_fields_are_cleaned(self):
        with tempfile.TemporaryDirectory() as folder:
            r = room(folder)
            saves.checkpoint(r)
            v = json.loads(gzip.decompress(r.path.read_bytes()))
            v['life'].update(effects=[{'charm': 'x', 'fly': 9, 'compass': 5, 'tonic': 10**400}, {'charm': 10**30}], wardrobe=[['knight', 'cape', 3, 'knight'], 'no'],
                             deals='bad')
            v['life']['bags'][0].update(charm=99, lure='3', ballPick='rocket')
            v['players'][0]['outfit'] = 'wizard'
            v['players'][1]['outfit'] = {'x': 1}
            r.path.write_bytes(gzip.compress(json.dumps(v).encode()))
            g = restored(r.path).game.field
            self.assertEqual([{'compass': 5.0}, {}], g.life.effects)
            self.assertEqual([['knight'], []], g.life.wardrobe)
            self.assertEqual([{}, {}], g.life.deals)
            self.assertEqual((5, 0), (g.life.bags[0]['charm'], g.life.bags[0]['lure']))
            self.assertNotIn('ballPick', g.life.bags[0])
            self.assertNotIn('outfit', g.players[0])
            self.assertNotIn('outfit', g.players[1])


class GearArt(unittest.TestCase):
    """Pixel art of the gear (web/gear_art.js): every piece can be drawn, and sword and shield
    follow the hands.
    """
    WEB = Path(__file__).resolve().parents[1]/'web'

    def node(self, body):
        script = """
const cells=[];const ctx=()=>({save(){},restore(){},scale(){},fillRect(){},drawImage(...a){cells.push(a.slice(1))}})
globalThis.document={createElement:()=>({width:0,height:0,getContext:ctx})}
const G=await import(%s);""" % json.dumps((self.WEB/'gear_art.js').as_uri())+body
        res = subprocess.run(['node', '--input-type=module', '-e', script], capture_output=True, text=True, timeout=60)
        self.assertEqual('', res.stderr)
        return json.loads(res.stdout)

    def test_every_accessory_is_drawn_from_every_side(self):
        out = self.node("""
const slots=%s,out={}
for(const [key,slot] of Object.entries(slots)){
  const row=[]
  for(let direction=0;direction<4;direction++)for(const walking of [false,true])for(let frame=0;frame<6;frame++)for(const stow of [false,true]){
    cells.length=0
    for(const layer of ['back','front'])G.drawGear(ctx(),{[slot]:key},{direction,layer,walking,frame,time:0,headY:-25,bob:0,stow})
    row.push([direction,cells.length])
  }
  out[key]={icon:G.gearIcon(key).length,empty:[...new Set(row.filter(r=>!r[1]).map(r=>r[0]))]}
}
console.log(JSON.stringify(out))""" % json.dumps(shop.ACCESSORY_SLOTS))
        self.assertEqual(set(shop.ACCESSORY_SLOTS), set(out))
        for key, got in out.items():
            self.assertGreater(got['icon'], 200, key)
            # Glasses and hairpins are hidden from behind and visible in every other direction.
            self.assertEqual([1] if key in ('heart_glasses', 'star_pins') else [], got['empty'], key)

    def test_sword_and_shield_follow_the_hands(self):
        """The table of hand positions matches the drawn figure: the cell of a visible hand really
        has the colour of skin.
        """
        near = self.node("""
const T=await import(%s),out=[]
for(const look of [0,3]){
  const px=new Map(),g={fillRect(x,y){px.set(x+','+y,this.fillStyle)}},s=T.lookOf(look),skin=n=>parseInt(s.skin.slice(n,n+2),16)
  T.paintTrainer(g,s)
  for(let d=0;d<4;d++)for(const w of [0,1])for(let f=0;f<6;f++)for(const h of ['right','left']){
    if(d===1||d!==3&&(d===0)!==(h==='right'))continue       // a hand behind the body is hidden
    let [x,y]=G.handAt(d,!!w,f,h)
    if(d===2)x=14-x
    let n=0
    for(const u of [0,1])for(const v of [0,1]){
      const c=px.get(((d*6+f)*T.CELL+T.CELL/2-8+x+u)+','+(w*32+y+v))
      if(c&&[1,3,5].every(k=>Math.abs(parseInt(c.slice(k,k+2),16)-skin(k))<45))n++
    }
    out.push([look,d,w,f,h,n])
  }
}
console.log(JSON.stringify(out))""" % json.dumps((self.WEB/'trainer_art.js').as_uri()))
        self.assertEqual(2*(12+12+24), len(near))
        self.assertEqual([], [row for row in near if row[-1] < 3])

    def test_every_trainer_fits_its_cell(self):
        """Every person and outfit has a picture for every direction and frame, with the feet on
        the same row; armour covers hair and ears.
        """
        out = self.node("""
const T=await import(%s),out=[]
const suit={hat:null,top0:'6f7c93',top1:'a9b6c8',top2:'eef4fb',bottom0:'474e62',bottom1:'67708a',accent0:'c43f3a',accent1:'e8665a',armor:{trim:'#f2b63f',plume:'#e2423f'}}
const paint=s=>{const px=new Map();T.paintTrainer({fillRect(x,y){px.set(x+','+y,this.fillStyle)}},s);return px}
T.PEOPLE.forEach((who,n)=>{
  const px=paint(T.lookOf(n)); let bad=0
  for(let c=0;c<24;c++)for(const r of [0,32]){
    let foot=0,top=32
    for(let x=0;x<T.CELL;x++){if(px.has((c*T.CELL+x)+','+(r+31)))foot++;for(let y=0;y<top;y++)if(px.has((c*T.CELL+x)+','+(r+y)))top=y}
    if(!foot||top<1||top>9)bad++                // the head starts in rows 1 to 9, tall hair included
  }
  if(px.has('undefined')||[...px.values()].some(c=>!/^#[0-9a-f]{6}$/.test(c)))bad+=100
  const hair=n<8?[...paint(T.lookOf(n,suit)).values()].filter(c=>c===who.hair).length:0
  out.push([n,bad,hair])
})
console.log(JSON.stringify(out))""" % json.dumps((self.WEB/'trainer_art.js').as_uri()))
        self.assertEqual([[n, 0, 0] for n in range(23)], out)

    def test_every_hat_fits_above_the_head(self):
        """The whole hat is inside the cell, also in the raised frame, and sits on the hair
        instead of floating.
        """
        source = (self.WEB/'art.js').read_text(encoding='utf-8')+(self.WEB/'trainer_art.js').read_text(encoding='utf-8')
        hats = sorted(set(re.findall(r"hat: ?'(\w+)'", source)+re.findall(r"someone\('\w+', '\w+', '(\w+)'", source))-{'none'})
        self.assertIn('wizard', hats)
        out = self.node("""
const out={}
for(const hat of %s)for(let d=0;d<4;d++){
  let top=99,low=-99,wide=0
  const g={scale(){},fillRect(x,y,w,h){top=Math.min(top,y);low=Math.max(low,y+h-1);wide=Math.max(wide,Math.abs(x),Math.abs(x+w))}}
  G.drawHat(g,hat,d); if(top<99)(out[hat]||=[]).push([d,top+6,low+6,wide])
}
console.log(JSON.stringify(out))""" % json.dumps(hats))
        self.assertEqual(set(hats), set(out))
        for hat, rows in out.items():
            for direction, top, low, wide in rows:
                self.assertGreaterEqual(top, 1, (hat, direction))
                self.assertGreaterEqual(low, 8, (hat, direction))
                self.assertLessEqual(wide, 12, (hat, direction))

    def test_the_map_gets_every_drawing_function_it_uses(self):
        """The map only gets the functions passed to initWorld: with one missing, the picture
        stops on riding or sitting down.
        """
        source = (self.WEB/'art.js').read_text(encoding='utf-8')
        given = re.search(r'world\.initWorld\(data, \{(.*?)\}\)', source, re.S).group(1)
        given = {part.split(':')[0].strip() for part in given.split(',')}
        for name in ('world.js', *('world/' + p.name for p in (self.WEB/'world').glob('*.js')), 'mounts.js', 'steeds.js', 'map_detail.js', 'town.js', 'north.js'):
            used = set(re.findall(r'(?<![\w.$])art\??\.(\w+)', (self.WEB/name).read_text(encoding='utf-8')))
            # only talk.js sets `talking`, in the close-up of a talk
            self.assertEqual(set(), used-given-{'talking'}, name)

    def test_the_page_can_load_it(self):
        from transport.resources import FILES
        for name in ('/gear_art.js', '/trainer_art.js'):
            self.assertTrue(FILES[name].exists())
        # while riding or sitting, sword and shield are on the back
        for name in ('mounts.js', 'world.js'):
            self.assertIn('art.stowed', (self.WEB/name).read_text(encoding='utf-8'))


if __name__ == '__main__':
    unittest.main()
