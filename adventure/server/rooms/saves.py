"""Versioned room checkpoints. No peer messages, pipes or in-progress simulations on disk."""
import gzip
import hashlib
import json
import logging
import os
from pathlib import Path
import secrets

from activities import shop
from activities.fishing import HOOK_STAY
from activities.life import HOUR
from activities.sea_life import called
from battle.bridge import PROJECT
from battle.trials import Trial
from creatures.field_data import DOWN_SECONDS, walker_like
from field.signs import migrate_signs
from field.wild import Field
from i18n import Name
from i18n.catalog import recall
from rooms.session import Adventure
from stories import registry
from stories.valley import VALLEY, inside as in_village
from world.rooms import ROOMS as OWN_ROOMS
from world.seas import SWIMMERS
from world.regions import (outside, REGION_IDS, Z, OUTDOORS, TOWN, HOME, GATES, ZONES, GYM_ROOMS,
                           MAPS, PASSABLE, center, clear, region_id, region_index)

# Save format version. Older saves go up step by step through MIGRATIONS; saves are always written
# in the newest version.
VERSION = 2
# What the region indexes in v1 saves mean: 0..11 outdoors (old NAMES order), 12..21 rooms (old
# ROOMS order). Frozen: v1 indexes are always read this way, whatever zones.py adds later.
V1_REGIONS = ('mist_pines', 'north_wind', 'moonview_cave', 'red_rock_valley', 'evergreen_wood',
              'windmill_meadow', 'ranch', 'starfall_lake', 'rocky_shore', 'tide_town', 'white_sand',
              'shipwreck_bay', 'room.lab', 'room.photo_studio', 'room.tackle_shop', 'room.bakery',
              'room.lighthouse', 'room.windmill', 'room.herder_hut', 'room.herbalist',
              'room.wreck_hold', 'room.miner_shelter')


def remap(v, fn):
    """Apply fn to every field that holds a region and return a new dict; the original stays
    unchanged.
    fn(old) returns the new value, or None when it is unknown: list entries are then dropped, a
    player's position stays None (loading puts them in Tide town), and so does the place a partner
    was met (area). Fields: player region, book area, visited, markers, respawn, finds, signs,
    region of wild partners, harvest cells.
    """
    v = dict(v)
    v['players'] = [dict(p, region=fn(p.get('region'))) for p in v.get('players') or []]
    data = v['data'] = dict(v.get('data') or {})
    if 'books' in data:
        data['books'] = [[dict(m, area=fn(m.get('area'))) for m in book] for book in data['books']]
    if 'visited' in data:
        data['visited'] = [[z for z in map(fn, row) if z is not None] for row in data['visited']]
    if 'markers' in data:
        data['markers'] = [[fn(m[0]), *m[1:]] if isinstance(m, list) and m and fn(m[0]) is not None
                           else None for m in data['markers']]
    if 'respawn' in data:
        data['respawn'] = [[t, fn(z), home] for t, z, home in data['respawn'] if fn(z) is not None]
    for k in ('finds', 'signs'):
        if isinstance(v.get(k), list):
            v[k] = [[z for z in map(fn, row if isinstance(row, list) else []) if z is not None]
                    for row in v[k]]
    v['monsters'] = [dict(m, region=fn(m.get('region'))) for m in v.get('monsters') or []
                     if fn(m.get('region')) is not None]
    v['harvest'] = [[[fn(k[0]), *k[1:]], t] for k, t in v.get('harvest') or []
                    if fn(k[0]) is not None]
    return v


def v1_region(z):
    return V1_REGIONS[z] if type(z) is int and 0 <= z < len(V1_REGIONS) else None


def v1_to_v2(v):
    """v1 to v2: region indexes become stable ids, and keys such as evidence:16 in `seen` become
    evidence:room.lighthouse. Everything else stays the same.
    """
    v = remap(v, v1_region)
    seen = []
    for row in v['data'].get('seen') or []:
        out = {}
        for k, x in row.items():
            if k.startswith('evidence:') and k[9:].isdigit():
                rid = v1_region(int(k[9:]))
                if rid:
                    k = 'evidence:'+rid
            out[k] = x
        seen.append(out)
    if 'seen' in v['data']:
        v['data']['seen'] = seen
    v['version'] = 2
    return v


MIGRATIONS = {1: v1_to_v2}


def upgrade(v):
    """Bring any older version up to VERSION. An unknown version, also a newer one, raises
    ValueError.
    """
    if not isinstance(v, dict):
        raise ValueError('save is not an object')
    try:
        while v.get('version') != VERSION:
            step = MIGRATIONS.get(v.get('version'))
            if not step:
                raise ValueError('unsupported save version %r'%v.get('version'))
            v = step(v)
    except (TypeError, AttributeError) as e:
        raise ValueError('malformed save') from e
    return v


def encode(v):
    """Runtime (indexes) to save (stable ids)."""
    return remap(v, region_id)


def decode(v):
    """Save (stable ids) to runtime (indexes of the current region tables)."""
    try:
        return remap(v, region_index)
    except (TypeError, AttributeError) as e:
        raise ValueError('malformed save') from e


def directory(lan=False):
    return Path(os.environ.get('PROLOGUE_DATA',
                               PROJECT/'build/prologue-saves'))/('lan' if lan else 'world')


def digest(key):
    return hashlib.sha256(key.encode()).hexdigest() if key else None


def snapshot(r):
    f = r.game.field
    a = f.life
    monsters = list(f.wild.values())+[b.target for b in dict.fromkeys(f.fights) if b
                                      and not isinstance(b, Trial)]
    return encode(dict(version=VERSION, gymLayout=2, hour=HOUR,
                       keys=r.saved_keys or [digest(k) for k in r.tokens], solo=f.solo,
                       players=f.town_saved(),
        data={k: getattr(f, k)
              for k in ('now', 'serial', 'books', 'party', 'flags', 'log', 'stats', 'seen',
             'visited', 'markers', 'next_ai', 'respawn', 'build_at', 'quiet_at', 'cooldown',
                        'keepsakes',
             # Fatigue from releases in a row (release.py). Old saves without it read as 0; the
             # release mark itself is in the book.
             'release_fatigue', 'wild_days',
             # Consecutive losses against bosses and leaders (Challenges.eased). Old saves without
             # it start at zero.
             'tries')},
        # effects, wardrobe and deals belong to the shop (shop.py); old saves without them get
        # defaults.
        # Bags go through saved_bags, which gives back the bait of a line in the water, because
        # the line itself is not saved.
        life={k: a.saved_bags() if k == 'bags' else getattr(a, k)
              for k in ('coins', 'bags', 'sprint', 'offset', 'effects', 'wardrobe', 'deals')},
        found=sorted(a.found), finds=[sorted(s) for s in f.finds],
                       signs=[sorted(s) for s in f.signs], monsters=monsters,
        harvest=[[list(k), v] for k, v in f.harvest.items() if v > f.now],
        # Field skills: trees and rocks cleared per player and boulders moved for both
        # (skills.py).
        skills=f.skill_state(),
        # One entry per story with a save_key. Saves from before an entry existed start that story
        # from its initial state.
        **registry.saved(f),
        # Title cards seen and the order of story maps (titles.py). Old saves derive it from the
        # visited regions.
        titles=f.title_state(),
        # Talks said only once that a trainer has not read to the end (dialogue.py): key,
        # region and how often it came back.
        unread=[[[key, region_id(z), times] for key, z, times in row] for row in f.unread_talks()],
        # What the friend settled for both while a trainer was away, until they have read it.
        decided=f.untold_decisions(),
        # The long talks this save knows about (Dialogue.load_long).
        longTalks=f.long_talks()))


def clean_tries(raw):
    return ({k: min(n, 99) for k, n in raw.items() if type(k) is str and type(n) is int and n > 0}
            if isinstance(raw, dict) else {})


def clean_keepsakes(raw):
    """One keepsake book per player: only pages with string id / title / text, and only the first
    page of each id.
    """
    out = []
    for row in (raw if isinstance(raw, list) else [])[:2]:
        pages, ids = [], set()
        for page in row if isinstance(row, list) else []:
            if (not isinstance(page, dict)
                or not all(isinstance(page.get(k), str) for k in ('id', 'title', 'text'))):
                continue
            if page['id'] in ids:
                continue
            ids.add(page['id'])
            pages.append(dict(page))
        out.append(pages)
    return out+[[] for _ in range(2-len(out))]


def checkpoint(r):
    if not r.path or not r.game.field:
        return
    path = r.path
    path.parent.mkdir(parents=True, exist_ok=True, mode=0o700)
    payload = json.dumps(snapshot(r), ensure_ascii=False, separators=(',', ':')).encode()
    tmp = path.with_suffix('.tmp')
    with tmp.open('wb') as out:
        out.write(gzip.compress(payload, compresslevel=1))
    os.replace(tmp, path)


# Field.gym_restore places players in the three rebuilt gyms (those with a plan).
EXPANDED_GYMS = {Z(r) for r, gym in GYM_ROOMS.items() if 'plan' not in gym}
REMODELED_REGIONS = {TOWN, *(Z(r) for r in OWN_ROOMS if r in REGION_IDS), *(Z(r) for r in ('fog_harbor', 'fog_woods', 'clock_district', 'maple_bridge', 'ranch',
                                            'wind_stones', 'deepwood', 'thunder_gorge',
                                            'mist_pines', 'shipwreck_bay', 'north_wind', 'red_rock_valley',
                                            'windmill_meadow', 'starfall_lake',
                                            'maple_wood', 'room.homing_tent',
                                            'room.maple_station', 'room.sprout_lobby'))}


def town_walkable(pos, z=TOWN):
    """When an old position is now inside a building, use the nearest free cell."""
    if clear(pos, z):
        return pos
    x, y = pos
    return min((center(u, v) for v, row in enumerate(MAPS[z]['rows'])
                for u, tile in enumerate(row) if tile in PASSABLE),
               key=lambda q: (q[0]-x)**2+(q[1]-y)**2)


def recall_texts(v):
    """A save holds finished sentences. Give those the game knows their templates back, so that
    either player can read them in another language. Names of players stay as they are; the solo
    companion has a name of the game.
    """
    players = [p if n and v['solo'] else dict(p, name=Name(p['name'])) if p.get('name') else p
               for n, p in enumerate(v['players'])]
    names = [p['name'] for p in players if isinstance(p.get('name'), Name)]
    plain = {k: v[k] for k in NOT_TEXT if k in v}
    data = {k: recall(x, names) if k in TEXT_DATA else x for k, x in v['data'].items()}
    return dict(recall({k: x for k, x in v.items() if k not in plain and k != 'data'}, names),
                **dict(plain, players=players, data=data))


# Parts of a save without sentences, which are left alone.
NOT_TEXT = ('players', 'monsters', 'harvest', 'keys', 'life', 'found', 'finds', 'signs', 'unread',
            'longTalks')
# The parts of `data` that hold sentences.
TEXT_DATA = ('flags', 'log', 'seen', 'keepsakes')


def restore(r, key):
    if not isinstance(key, str) or not key:
        return False
    raw = r.path.read_bytes()
    v = json.loads(gzip.decompress(raw))
    old = v.get('version') if isinstance(v, dict) else None
    v = upgrade(v)
    if digest(key) not in v['keys']:
        return False
    # Same version but an older story (no `tries`): loading rewrites progress, so keep a copy as
    # well.
    before_story = old == VERSION and 'tries' not in v['data']
    if old != VERSION or before_story:
        # First load of an older save: keep the original as .v<version>.bak, because the next save
        # writes the new version.
        try:
            backup = r.path.with_name(r.path.name+('.story.bak' if before_story
                                                   else '.v%s.bak'%old))
            if not backup.exists():
                # Write a temporary file and rename it, so that a full disk never leaves half a
                # backup that looks complete.
                tmp = backup.with_name(backup.name+'.tmp')
                try:
                    tmp.write_bytes(raw)
                    os.replace(tmp, backup)
                finally:
                    tmp.unlink(missing_ok=True)
        except OSError:
            logging.exception('Could not back up old save')
    v = recall_texts(decode(v))
    g = Adventure()
    g.solo = v['solo']
    g.revision += 1
    g.players = v['players']
    for p in g.players:
        p.update(battling=False, moving=False)
        # Always-run was removed: switch it off in old saves as well.
        p['run'] = False
    g.kind = 'field'
    # Construct the field without altering the checkpoint's two positions.
    for p in g.players:
        # The region id is not in the tables (should not happen): use the start of Tide town, so
        # that the main loop never gets None as an index.
        if p.get('region') is None or outside(p['region']) in Field.roadworks:
            p.update(region=TOWN, pos=list(HOME))
        elif p['region'] in EXPANDED_GYMS:
            if not v.get('gymLayout'):
                # The old single-room floor is now past the staff checkpoints.
                gate = GATES[p['region']][0]
                p['pos'] = center(gate['x'], gate['y']-1)
            else:
                p['pos'] = town_walkable(p['pos'], p['region'])
        elif p['region'] in REMODELED_REGIONS:
            p['pos'] = town_walkable(p['pos'], p['region'])
    first = [dict(p) for p in g.players]
    f = g.field = Field(g.players, g.solo)
    for i, p in enumerate(g.players):
        p.update(first[i])
    for k, x in v['data'].items():
        setattr(f, k, x)
    # The clock first: stories correct old flags by the day (the hook `migrate` in clean_party).
    for k, x in v['life'].items():
        setattr(f.life, k, x)
    # A game hour took 20 seconds before saves said how long it is: the same day and hour go on.
    length = v.get('hour', 20)
    if type(length) in (int, float) and length > 0 and length != HOUR:
        f.life.offset = (f.life.offset+f.now)*HOUR/length-f.now
        f.life.deals = [{}, {}]  # the days of the shops have other numbers now
    f.clean_party()
    # Keepsakes were added within v2; bad data counts as an empty book.
    f.keepsakes = clean_keepsakes(v['data'].get('keepsakes'))
    f.tries = clean_tries(v['data'].get('tries'))
    f.life.found = set(v['found'])
    f.finds = list(map(set, v['finds']))
    f.harvest = {tuple(k): t for k, t in v['harvest']}
    # Old saves have no signposts: grant them for visited regions. Tide town is always unlocked.
    if isinstance(v.get('signs'), list):
        f.signs = [{z for z in (s if isinstance(s, list) else []) if type(z) is int
                    and 0 <= z < OUTDOORS}|{TOWN} for s in v['signs']][:2]
        f.signs += [{TOWN} for _ in range(2-len(f.signs))]
    else:
        f.signs = migrate_signs(f.visited, f.finds, f.seen)
    f.load_skills(v.get('skills'))
    f.settle_records()
    registry.load(f, v)
    f.load_titles(v.get('titles'))
    f.load_unread(v.get('unread'))
    f.load_decided(v.get('decided'))
    for settle in registry.hooks('settle'):
        settle(f, v)
    f.load_long(v.get('longTalks'))
    try:
        f.unstick()
    except Exception:
        logging.exception('unstick after restore failed')
    f.set_apart(0)
    f.set_apart(1)
    f.wild.clear()
    for group in f.local:
        group.clear()
    for m in v['monsters']:
        # Wild partners only live outdoors. Drop bad data in rooms, or the main loop would index
        # the zone table out of range.
        if type(m.get('region')) is not int or not 0 <= m['region'] < OUTDOORS:
            continue
        # A hooked partner belongs to its angler. Drop it when owner is not exactly 0 or 1, or the
        # view and tick_hooked would raise on every broadcast and tick.
        # Partners in the water are not kept, except one that somebody called; new ones come with the next ride.
        if m.get('water') and not called(m):
            continue
        # Species that only swim used to stand on land as well. One that was called goes into the nearest water.
        # Of the others, and where there is no room, one that walks and is about as rare takes the place. One
        # that was just beaten stays for the ball.
        if (m.get('key') in SWIMMERS and not m.get('water') and not m.get('hooked')
            and not m.get('down', 0) > f.now and not (called(m) and f.into_the_water(m))):
            m['key'], m['rank'] = walker_like(m['region'], m.get('rank', 0))
        if m.get('hooked') and not (type(m.get('owner')) is int and m['owner'] in (0, 1)):
            continue
        # No wild partners live in the old village any more, so do not restore those that stood
        # there.
        if m['region'] == VALLEY and in_village(m['pos']):
            continue
        # Even older saves have berry fields (fed, bonus) and no field for lying down; migrate
        # them so that no key is missing.
        for old in ('fed', 'bonus', 'food', 'down_team'):
            m.pop(old, None)
        m.setdefault('down', 0)
        m.setdefault('down_by', None)
        m.setdefault('emote', 0)
        # Maple town only has a few wild partners now; do not restore the surplus.
        if (len(f.local[m['region']]) >= ZONES[m['region']].get('population', 999)
            and not m.get('hooked')):
            continue
        if m['region'] in REMODELED_REGIONS and not m.get('water'):
            m['pos'] = town_walkable(m['pos'], m['region'])
            m['home'] = town_walkable(m['home'], m['region'])
        f.wild[m['id']] = f.local[m['region']][m['id']] = m
    # The result screen is not saved, so partners lying down start their 20 second countdown at
    # once instead of waiting DOWN_HOLD.
    for m in f.wild.values():
        if m['down'] > f.now:
            m['down'] = m['next'] = min(m['down'], f.now+DOWN_SECONDS)
    f.downed = {m['id'] for m in f.wild.values() if m['down'] > f.now}
    # Hooked partners are saved with the wild ones (hooked is the time they jump back).
    f.hooked = {m['id'] for m in f.wild.values() if m.get('hooked')}
    # Give them a new waiting time, since theirs may have run out during a battle.
    for m in f.wild.values():
        if m.get('hooked'):
            m['hooked'] = f.now+HOOK_STAY
    # Older saves had no refresh dates. Regenerate each ordinary population on its next visit.
    raw_days = v['data'].get('wild_days', {})
    f.wild_days = ({k: d for k, d in raw_days.items() if k in REGION_IDS[:OUTDOORS]
                    and type(d) is int} if isinstance(raw_days, dict) else {})
    f.serial = max(f.serial, max(f.wild, default=0))
    for bag in f.life.bags:
        bag.pop('special', None)
        bag.pop('autoSweet', None)
    # Shop fields: defaults for missing ones, no bad data, and only outfits from the player's own
    # wardrobe.
    shop.clean_save(f)
    f.respawn = []
    f.last_refresh = f.now
    f.pressed_at = [f.now, f.now]
    f.sky_step = -1
    f.start_weather()
    f.life.gather(f.now, f.life.night(f.now), f.sky)
    # Recompute the cap from the current badges. This only changes the experience shown for the
    # next level.
    for i in range(len(f.books)):
        f.refresh_caps(i)
    r.game = g
    r.saved_keys = v['keys']
    # Non-None sentinel reserves the other seat until its owner returns.
    r.tokens = [secrets.token_urlsafe(24) if h else None for h in v['keys']]
    r.tokens[v['keys'].index(digest(key))] = key
    return True
