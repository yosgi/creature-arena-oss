"""Play any scene of the story from the terminal and look at pictures of it.

    python3 adventure/tools/stage/stage.py open [--solo] [--size 1280x720] [--lang en] [--phone] [--battles]
                                                  [--egg] [--fresh]
    python3 adventure/tools/stage/stage.py scene NAME       # see scenes/, `scenes` lists them
    python3 adventure/tools/stage/stage.py do "walk up 1; key f; film talk 6 9; text"
    python3 adventure/tools/stage/stage.py sheet OUT NAME ... [--cols 3]
    python3 adventure/tools/stage/stage.py run "s.at('tide_town', 30, 20)"
    python3 adventure/tools/stage/stage.py map tide_town    # one picture of the whole map
    python3 adventure/tools/stage/stage.py state | shots | log | close

`do` only uses the keyboard, the mouse and a finger, like a player: walk, walk2 (second player), key, hold,
release, type, click, press, wait, shot, film, text, size, reload, eval. In couch play the first player
walks with WASD and confirms with f, the second with the arrows and k; alone, e confirms.
`--egg` adds the easter egg of the tests, for the scenes egg-*. `--fresh` opens the title page like a first
visit: no game, no tutorial seen; `run` then works on the game started there.
`run` executes Python on the server with `s` (class Stage in server.py) and `f` (the Field).

STAGE_NAME keeps several stages apart. At most STAGE_LIMIT (3) browsers are open at once, `open`
waits for a free place. Needs Node, playwright-core (STAGE_PLAYWRIGHT) and Pillow for `sheet`.
"""
import argparse
import fcntl
import json
import os
import secrets
import shutil
import signal
import socket
import subprocess
import sys
import tempfile
import time
import urllib.request
from pathlib import Path

HERE = Path(__file__).resolve().parent
BASE = Path(os.environ.get('STAGE_HOME') or Path(tempfile.gettempdir())/'story-stage')
NAME = os.environ.get('STAGE_NAME', 'main')
HOME = BASE/NAME
LIMIT = int(os.environ.get('STAGE_LIMIT', 3))


def alive(pid):
    try:
        os.kill(pid, 0)
        return True
    except (OSError, TypeError):
        return False


def info(home=None):
    try:
        return json.loads(((home or HOME)/'stage.json').read_text())
    except (OSError, ValueError):
        return None


def save(now):
    """Only this user may read it: the secret lets one run code on the stage."""
    path = HOME/'stage.json'
    with open(os.open(path, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600), 'w') as out:
        json.dump(now, out)
    path.chmod(0o600)


def child(pid, now):
    """Whether pid still is the server or the browser of this stage. The number of a process that
    has ended may belong to any other program by now."""
    words = command(pid).split()
    return (str(now.get('game')) in words
            and any(Path(w).name in ('server.py', 'browser.cjs') for w in words))


def command(pid):
    if not alive(pid):
        return ''
    return subprocess.run(['ps', '-p', str(pid), '-o', 'command='], capture_output=True,
                          text=True).stdout


def running():
    """Stages that are open or just opening."""
    rows = [(p.parent.name, info(p.parent) or {}) for p in BASE.glob('*/stage.json')]
    return [name for name, now in rows
            if any(child(pid, now) or 'stage.py' in command(pid) for pid in now.get('pids', []))]


def reserve(ports):
    """Take a place, or return False. Counting and taking are one step for all callers."""
    BASE.mkdir(parents=True, exist_ok=True)
    with (BASE/'places.lock').open('w') as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        if len(running()) >= LIMIT:
            return False
        shutil.rmtree(HOME, ignore_errors=True)
        (HOME/'shots').mkdir(parents=True)
        save(dict(ports, pids=[os.getpid()]))
        return True


def free_port():
    with socket.socket() as probe:
        probe.bind(('127.0.0.1', 0))
        return probe.getsockname()[1]


def post(port, path, body, timeout=600):
    secret = (info() or {}).get('secret', '')
    request = urllib.request.Request('http://127.0.0.1:%d%s' % (port, path), body.encode(),
                                     {'X-Stage': secret, 'Content-Type': 'text/plain'})
    with urllib.request.urlopen(request, timeout=timeout) as answer:
        return json.load(answer)


def stage():
    now = info()
    if not now or not any(child(pid, now) for pid in now['pids']):
        sys.exit('No stage "%s" is open.' % NAME)
    return now


def show(answer):
    if answer['out'].strip():
        print(answer['out'].rstrip())
    if not answer['ok']:
        sys.exit(1)


def wait_for(call, seconds, what):
    end = time.monotonic()+seconds
    while True:
        try:
            return call()
        except OSError:
            if time.monotonic() > end:
                close()
                sys.exit('%s did not start, see %s' % (what, HOME))
            time.sleep(.3)


def open_stage(args):
    close()
    end = time.monotonic()+args.patience
    game, control = free_port(), free_port()
    now = dict(game=game, control=control, secret=secrets.token_hex(24))
    while not reserve(now):
        if time.monotonic() > end:
            sys.exit('All %d places are taken: %s' % (LIMIT, ', '.join(running())))
        time.sleep(3)
    pids = []

    def start(line, log):
        with (HOME/log).open('wb') as out:
            process = subprocess.Popen(line, stdout=out, stderr=out, stdin=subprocess.DEVNULL,
                                       start_new_session=True,
                                       env=dict(os.environ, STAGE_SECRET=now['secret']))
        pids.append(process.pid)
        # This process keeps the place until both are up.
        save(dict(now, pids=[os.getpid(), *pids]))
    start([sys.executable, str(HERE/'server.py'), '--port', str(game), '--data', str(HOME/'saves'),
           *(['--egg'] if args.egg else [])],
          'server.log')
    room = wait_for(lambda: post(game, '/stage', 's.new(solo=%r)' % args.solo), 40, 'The server')
    # Pictures use the usual clock: a few steps, so that the field has a first view.
    options = dict(code=room['code'], keys=room['keys'], solo=args.solo, size=args.size,
                   lang=args.lang, phone=args.phone, battles=args.battles, fresh=args.fresh)
    start(['node', str(HERE/'browser.cjs'), str(control), str(game), str(HOME/'shots'),
           json.dumps(options)], 'browser.log')
    answer = wait_for(lambda: post(control, '/', '[]'), 60, 'The browser')
    save(dict(now, pids=pids))
    show(answer)
    print('Open: http://127.0.0.1:%d/  pictures: %s' % (game, HOME/'shots'))


def close(*_):
    now = info() or {}
    pids = [pid for pid in now.get('pids', []) if child(pid, now)]
    for sign, seconds in ((signal.SIGTERM, 4), (signal.SIGKILL, 1)):
        for pid in pids:
            if child(pid, now):
                os.kill(pid, sign)
        end = time.monotonic()+seconds
        while any(child(pid, now) for pid in pids) and time.monotonic() < end:
            time.sleep(.1)
    (HOME/'stage.json').unlink(missing_ok=True)


def sheet(args):
    """Put pictures side by side, in reading order, each with its name."""
    from PIL import Image, ImageDraw
    paths = []
    for name in args.names:
        found = sorted((HOME/'shots').glob(name+'.png')) or sorted((HOME/'shots').glob(name+'-*.png'))
        if not found:
            sys.exit('No picture '+name)
        paths += found
    pictures = [Image.open(p).convert('RGB') for p in paths]
    width = args.width//args.cols
    rows = []
    for n in range(0, len(pictures), args.cols):
        rows.append([p.resize((width, p.height*width//p.width)) for p in pictures[n:n+args.cols]])
    out = Image.new('RGB', (width*args.cols, sum(max(p.height for p in row)+16 for row in rows)), '#111')
    pen, y, n = ImageDraw.Draw(out), 0, 0
    for row in rows:
        for k, picture in enumerate(row):
            pen.text((k*width+4, y+2), paths[n].stem, fill='#ffd')
            out.paste(picture, (k*width, y+16))
            n += 1
        y += max(p.height for p in row)+16
    target = Path(args.out)
    target = target if target.suffix else HOME/'shots'/(args.out+'.png')
    out.save(target)
    print(target)


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawTextHelpFormatter)
    sub = parser.add_subparsers(dest='cmd', required=True)
    one = sub.add_parser('open')
    one.add_argument('--solo', action='store_true')
    one.add_argument('--phone', action='store_true')
    one.add_argument('--battles', action='store_true', help='load the arena too, for real battles')
    one.add_argument('--egg', action='store_true', help='with the easter egg of the tests')
    one.add_argument('--fresh', action='store_true', help='the title page of a first visit')
    one.add_argument('--size', default='1280x720')
    one.add_argument('--lang', default='zh-CN')
    one.add_argument('--patience', type=int, default=540, help='seconds to wait for a free place')
    for name, value in (('scene', 'name'), ('do', 'commands'), ('run', 'code')):
        sub.add_parser(name).add_argument(value)
    one = sub.add_parser('sheet')
    one.add_argument('out')
    one.add_argument('names', nargs='+')
    one.add_argument('--cols', type=int, default=3)
    one.add_argument('--width', type=int, default=1500)
    one = sub.add_parser('map', help='picture of a whole region with its places')
    one.add_argument('zone')
    for name in ('scenes', 'state', 'shots', 'log', 'close', 'list'):
        sub.add_parser(name)
    args = parser.parse_args()
    if args.cmd == 'open':
        open_stage(args)
    elif args.cmd == 'close':
        close()
    elif args.cmd == 'list':
        print('\n'.join(running()))
    elif args.cmd == 'sheet':
        sheet(args)
    elif args.cmd == 'shots':
        print('\n'.join(str(p) for p in sorted((HOME/'shots').glob('*.png'))))
    elif args.cmd == 'log':
        for name in ('server.log', 'browser.log'):
            print('== '+name, (HOME/name).read_text()[-3000:], sep='\n')
    elif args.cmd == 'map':
        size = post(stage()['game'], '/stage', 's.stand(%r)' % args.zone)
        show(dict(size, out='') if size['ok'] else size)
        post(stage()['control'], '/', json.dumps([['wait', '2']]))
        name = 'map-'+args.zone.replace('.', '-')
        show(post(stage()['control'], '/', json.dumps([['map', name, *size['out'].split()]])))
        print(HOME/'shots'/(name+'.png'))
    elif args.cmd == 'do':
        words = [part.split() for part in args.commands.split(';') if part.strip()]
        show(post(stage()['control'], '/', json.dumps(words)))
    else:
        code = {'scene': lambda: 's.scene(%r)' % args.name, 'run': lambda: args.code,
                'scenes': lambda: "print('\\n'.join(sorted(s.scenes())))",
                'state': lambda: 's.state()'}[args.cmd]()
        show(post(stage()['game'], '/stage', code))
        if args.cmd == 'scene':  # a new room, which the page has to enter
            show(post(stage()['control'], '/', '[["reload"]]'))


if __name__ == '__main__':
    main()
