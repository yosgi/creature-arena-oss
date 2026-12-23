"""Helper: read the short scenes (field/dialogue.py, tell) that wait on the screen."""
from field.dialogue import WORD


def read_all(f):
    for _ in range(20):
        open_ = [i for i in range(2) if f.panel[i] and f.panel[i][0] == WORD]
        if not open_:
            return
        for i in open_:
            f.act(i, 'dismiss', None)
