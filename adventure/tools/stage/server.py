"""The story server with one room that can be put into any scene. Started by stage.py.

Development only: it listens on this computer, and /stage runs Python code sent by stage.py.
"""
import argparse
import hmac
import importlib.util
import io
import os
import sys
import traceback
from contextlib import redirect_stdout
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parents[1]/'server'))

from aiohttp import web  # noqa: E402

CODE = 'STAGE222'
KEYS = ('stage-one', 'stage-two')


class Stage:
    """What a scene and `stage.py run` work with: `s.f` is the Field."""

    def __init__(self, app):
        self.app = app
        self.solo = False

    @property
    def room(self):
        """The room of the stage, or with --fresh the one that was started on the title page."""
        rooms = self.app['rooms']
        started = [code for code in rooms if code != CODE]
        return rooms[started[-1] if started else CODE]

    @property
    def f(self):
        return self.room.game.field

    def new(self, solo=False, partners=(0, 1), looks=(0, 1)):
        """A new game right after the choice of the first partners."""
        from i18n import Name
        from rooms import saves
        from rooms.room import Room
        self.solo = solo
        old = self.app['rooms'].get(CODE)
        if old:
            old.close_matches()
        room = Room()
        room.path = saves.directory(False)/(CODE+'.gz')
        room.tokens = [KEYS[0], None if solo else KEYS[1]]
        game = room.game
        for i, name in enumerate(('阿曜', '小薇')):
            game.players[i].update(name=Name(name), look=looks[i])
        game.solo = solo
        game.open_picker()
        for i in range(1 if solo else 2):
            game.choose(i, [partners[i]])
        self.app['rooms'][CODE] = room
        return self.f

    def quiet(self):
        """Close every dialogue, card and result."""
        f = self.f
        f.panel, f.words, f.listen = [None, None], [[], []], [None, None]
        f.results, f.gains, f.cards_due = [None, None], [None, None], [False, False]
        f.life.talk = [None, None]
        for i in (0, 1):
            f.changes[i] += 1

    def station(self, n):
        """Finish the first n parts of the story: 0 the lake is open, 1 the lake is over, 2 the misty
        woods, 3 the bay, 4 the red rock valley, 5 the old school, 6 the north mountain."""
        from stories import fog_data as fog, lake_stage as lake, north_data as north, school, story_order
        from stories import bay_data as bay, valley_words as valley
        from stories.lake import LAPRAS
        from stories.ranch import CHOICE, EVIDENCE, FRAUD
        # Every flag that playing a part leaves behind, not only the one that opens the next road: without
        # lake_home, for one, Ampharos is still away from its lighthouse.
        # The old photo is found but not given: that is played in Tide town, and no part needs it.
        today = str(self.f.life.day(self.f.now)-2)
        parts = [
            {**dict.fromkeys((lake.SEEN, lake.FIRST, *lake.AFTER, lake.HEARD, *lake.KNOT, lake.NET, lake.SWUM, lake.ASKED,
                              LAPRAS, 'spring'), '1'), lake.CAME: 'gone'},
            {**dict.fromkeys((fog.START, *fog.HEARD.values(), fog.THIN, fog.WON, *fog.FOUND, fog.FOX), '1'),
             fog.ROUTE: 'straight', fog.END: 'straight'},
            {**dict.fromkeys((bay.MET, bay.TALK, *bay.SITES, bay.GYARADOS, bay.RAIN, bay.BYE, bay.SENT, bay.HOME, bay.PHOTO),
                             '1'), bay.DAY: today, bay.LOOKED: today, bay.BUILT: str(max(bay.REPAIR))},
            {**dict.fromkeys((valley.SEEN_WELL, valley.SEEN_GRAVE, valley.REST), '1'), valley.FOX: valley.STOP,
             valley.FADE: 'done', valley.CHOICE: 'stop', valley.DAY: today},
            {**dict.fromkeys((school.START, *school.FOUND, school.PLAYED, school.COUNTED, school.DONE, school.NORTH), '1'),
             school.WHERE: '0:0', school.END: school.STAY, school.END_DAY: int(today)},
            {**dict.fromkeys((*north.MATERIALS, north.MACHAMP, 'north_nest', 'north_met', north.TOLD), '1'),
             north.STEP: 'done', north.CHOICE: 'stay', north.DAY: int(today), north.HOME: '012'}]
        f = self.f
        f.tide_story.update(active=True, met=True, heard=True, accepted=True, choice=['keep', 'keep'],
                            opening=[True, True], departure=[True, True])
        for row in f.seen:
            row.update(tide='胜利', wind='胜利')
        f.flags.update({'road': '卡比兽醒了，让开了路。', 'road_method': 'bread', 'meadow_mill': '1', 'meadow_met': '1',
                        EVIDENCE: '1', CHOICE: 'refused', FRAUD: '1'})
        for part in parts[:n]:
            f.flags.update(part)
        if bay.PHOTO in f.flags:
            f.bay_keep_photo()  # and in the album
        f.order_told = None
        assert len(parts) < len(story_order.STAGES)
        self.quiet()

    def at(self, zone, x, y, seat=None):
        """Put both trainers (or one) on a cell; zone is a text id such as tide_town."""
        from world.regions import Z, center
        for i in (0, 1) if seat is None else (seat,):
            self.f.stop(i)
            self.f.players[i].update(region=Z(zone), pos=center(x+(i if seat is None else 0), y))
            self.f.players[i].setdefault('face', 0)
            self.f.changes[i] += 1

    def stand(self, zone):
        """Go to the middle of a region, on the nearest free cell. Prints its size."""
        from world.regions import MAPS, PASSABLE, Z
        rows = MAPS[Z(zone)]['rows']
        w, h = len(rows[0]), len(rows)
        x, y = min(((x, y) for y in range(h) for x in range(w-1)
                    if rows[y][x] in PASSABLE and rows[y][x+1] in PASSABLE),
                   key=lambda c: abs(c[0]-w/2)+abs(c[1]-h/2))
        self.at(zone, x, y)
        print(w, h)

    def clock(self, hour):
        """Set the time of day, 0 to 24."""
        from activities.life import HOUR
        life = self.f.life
        now = (life.offset+self.f.now)/HOUR
        life.offset += ((hour-now) % 24)*HOUR

    def lead(self, form, level=12, seat=0):
        """Give this trainer a partner and let it walk in front. Returns its slot."""
        from battle.encounter import member
        from creatures.field_data import FORMS, ROOT
        f = self.f
        key = form if form in FORMS else None
        # Its family is that of the first form: a grown one alone could not go into a battle.
        mon = member(ROOT.get(form, form), level, f.players[seat]['region'])
        if key and mon.get('form') != form:
            mon['form'] = form
        f.add_mon(seat, mon)
        slot = len(f.books[seat])-1
        f.party[seat] = [slot]+[n for n in f.party[seat] if n != slot][:5]
        f.players[seat]['slot'] = slot
        f.players[seat]['lead'] = f.books[seat][slot]['form']
        f.changes[seat] += 1
        return slot

    def win(self, outcome='A'):
        """End the running story battle; outcome B is a loss."""
        for fight in {id(b): b for b in self.f.fights if b}.values():
            self.f.finish_trial(fight, outcome)

    def scenes(self):
        out = {}
        for path in sorted((HERE/'scenes').glob('*.py')):
            spec = importlib.util.spec_from_file_location('stage_scene_'+path.stem, path)
            module = importlib.util.module_from_spec(spec)
            spec.loader.exec_module(module)
            out.update(module.SCENES)
        return out

    def scene(self, name):
        scenes = self.scenes()
        if name not in scenes:
            raise SystemExit('Unknown scene. Known: '+', '.join(sorted(scenes)))
        scenes[name](self)

    def state(self):
        """What a player could know, for reading in a terminal."""
        from world.regions import REGION_IDS, cell
        f = self.f
        out = ['clock %04.1f  day %d  sky %s' % (f.life.hour(f.now) if hasattr(f.life, 'hour')
               else (f.life.offset+f.now)/3600 % 24, f.life.day(f.now), f.view(0)['trip']['sky']
               if not f.fights[0] and not f.results[0] else '-')]
        for i, p in enumerate(f.players):
            goal = None
            if not f.fights[i] and not f.results[i]:
                goal = f.view(i).get('goal')
            out.append('%dP %s %s %s lead=%s panel=%s fight=%s goal=%s' % (
                i+1, p['name'], REGION_IDS[p['region']], tuple(cell(p['pos'])), p.get('lead'),
                f.panel[i] and f.panel[i][0], bool(f.fights[i]),
                goal and '%s @%s(%s,%s)' % (goal['name'], REGION_IDS[goal['z']], goal['x'], goal['y'])))
        return '\n'.join(out)


def allowed(request, secret, port):
    """/stage runs code, so it only answers stage.py, which knows the secret of this stage, and
    only under the name of this computer: a web page can point a name of its own here."""
    return bool(secret and hmac.compare_digest(request.headers.get('X-Stage', '').encode(), secret.encode())
                and request.headers.get('Host') in ('127.0.0.1:%d' % port, 'localhost:%d' % port))


async def control(request):
    if not allowed(request, request.app['stage_secret'], request.app['stage_port']):
        raise web.HTTPForbidden()
    stage, out = request.app['stage'], io.StringIO()
    code = (await request.read()).decode()
    space = dict(s=stage, f=stage.f if request.app['rooms'] else None)
    ok = True
    with redirect_stdout(out):
        try:
            try:
                value = eval(compile(code, 'stage', 'eval'), space)
                if value is not None:
                    print(value)
            except SyntaxError:
                exec(compile(code, 'stage', 'exec'), space)
        except BaseException:
            ok = False
            print(traceback.format_exc(limit=-3))
    if request.app['rooms']:
        stage.room.change = True
    return web.json_response(dict(ok=ok, out=out.getvalue(), code=CODE, keys=KEYS))


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--port', type=int, required=True)
    parser.add_argument('--data', required=True)
    parser.add_argument('--egg', action='store_true')
    args = parser.parse_args()
    os.environ['PROLOGUE_DATA'] = args.data
    # Real battles need Godot; without a build of the arena, `win` ends them.
    if args.egg:
        # The easter egg of the tests, for looking at the parts that all eggs share (scenes/eggs.py). It is
        # not in the game: whoever plays must not see a partner notice it.
        sys.path.append(str(HERE.parents[1]/'tests'))
        import sample_egg
        sample_egg.install()
    import server
    app = server.make_app()
    app['stage'] = Stage(app)
    app['stage_secret'], app['stage_port'] = os.environ.pop('STAGE_SECRET', ''), args.port
    app.router.add_post('/stage', control)
    app['stage'].new()
    web.run_app(app, host='127.0.0.1', port=args.port, access_log=None)


if __name__ == '__main__':
    main()
