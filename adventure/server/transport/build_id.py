"""Build id shared by server and client, so that an outdated page reloads itself.
The protocol changes with the code. A page left open during a deployment reconnects with old
scripts and would break on new messages, and the server is deployed before the web pages. So the
server sends its build id when a player joins, and the client reloads when its own differs
(web/build.js).

Both sides derive it in the same way:
- Server (server_build): PROLOGUE_BUILD_ID, then <repository>/.deploy_commit written by the
deployment, then the fallback.
- Client on Pages (client_build, written to info.json by package_web.py): ARENA_SOURCE_COMMIT from
tools/cloudflare/build.sh, then the fallback.
- Local development (server.py serves files and info.json): the client gets the server's id, so
they always match and never loop.
- Fallback: a hash of the published js, css and html files in web/. The same code gives the same
id on both sides, and it is computed once at start, so editing files does not cause a reload loop.
"""
import hashlib
import os
from pathlib import Path
import re

ROOT = Path(__file__).resolve().parents[2]
PROJECT = ROOT.parent
# Only safe characters such as those of a commit id, because the value goes into JSON and a
# sessionStorage key.
SAFE = re.compile(r'^[0-9A-Za-z._-]{1,64}$')


def files_hash(files):
    """files: {url: path}. Hash the text files under web/, sorted by url, and return 'dev-' plus
    the first 16 hex digits of the SHA-256.
    """
    h = hashlib.sha256()
    for url in sorted(files):
        path = Path(files[url])
        if ROOT/'web' not in path.parents or path.suffix not in ('.js', '.css', '.html'):
            continue
        h.update(url.encode()+b'\0')
        h.update(path.read_bytes()+b'\0')
    return 'dev-'+h.hexdigest()[:16]


def clean(value):
    value = (value or '').strip()
    return value if SAFE.match(value) and value != 'unknown' else ''


def server_build(files, env=os.environ, project=PROJECT):
    stamped = project/'.deploy_commit'
    deployed = stamped.read_text(encoding='utf-8') if stamped.is_file() else ''
    return clean(env.get('PROLOGUE_BUILD_ID')) or clean(deployed) or files_hash(files)


def client_build(files, env=os.environ):
    return clean(env.get('ARENA_SOURCE_COMMIT')) or files_hash(files)
