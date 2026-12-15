"""Server-owned partner collection. A room holds a view, never the credential."""
import hashlib
import re
import sqlite3
from bisect import bisect_right
from pathlib import Path
from roster import FAMILIES, PARTNERS

THRESHOLDS = (0, 40, 100, 160, 240, 340, 460, 600, 760, 940)
REQUIREMENTS = (2, 4)


def describe(index, xp):
    level = bisect_right(THRESHOLDS, xp)
    limit = THRESHOLDS[level] if level < len(THRESHOLDS) else None
    stages = PARTNERS[index]['stages']
    gates = [n if n > level else 0 for n in REQUIREMENTS[:len(stages)-1]]
    return dict(level=level, xp=xp, start=THRESHOLDS[level-1], next=limit, gates=gates)


class Collection:
    def __init__(self, token=None, directory=None):
        self.records = {}
        self.db = None
        if not directory or not isinstance(token, str) or not re.fullmatch('[0-9a-f]{64}', token):
            return
        self.owner = hashlib.sha256(token.encode('ascii')).hexdigest()
        path = Path(directory)
        path.mkdir(mode=0o700, parents=True, exist_ok=True)
        self.db = path / 'partners.sqlite3'
        con = sqlite3.connect(self.db)
        try:
            con.execute('CREATE TABLE IF NOT EXISTS partners (owner TEXT, family TEXT, xp INTEGER NOT NULL, PRIMARY KEY (owner, family))')
            for family, xp in con.execute('SELECT family, xp FROM partners WHERE owner=?', (self.owner,)):
                if family in FAMILIES:
                    index = FAMILIES.index(family)
                    self.records[index] = describe(index, xp)
        finally:
            con.close()

    def earn(self, team, amount):
        if not team:
            return
        if not self.db:
            for index in team:
                xp = self.records.get(index, {}).get('xp', 0)
                self.records[index] = describe(index, min(xp + amount, THRESHOLDS[-1]))
            return
        # Increment in SQL so two rooms on the same device don't overwrite each other.
        con = sqlite3.connect(self.db)
        pending = {}
        try:
            with con:
                for index in team:
                    key = (self.owner, FAMILIES[index])
                    con.execute('INSERT INTO partners VALUES (?, ?, ?) ON CONFLICT(owner, family) '
                                'DO UPDATE SET xp=min(xp+excluded.xp, ?)', (*key, amount, THRESHOLDS[-1]))
                    xp, = con.execute('SELECT xp FROM partners WHERE owner=? AND family=?', key).fetchone()
                    pending[index] = describe(index, xp)
        finally:
            con.close()
        self.records.update(pending)

    def gates(self, team):
        return [self.records.get(i, describe(i, 0))['gates'] for i in team]
