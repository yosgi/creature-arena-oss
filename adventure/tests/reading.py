"""Helper: read the short scenes (field/dialogue.py, tell) that wait on the screen."""
from field.dialogue import WORD


def read_all(f):
    for _ in range(20):
        open_ = [i for i in range(2) if f.panel[i] and f.panel[i][0] == WORD]
        if not open_:
            return
        for i in open_:
            f.act(i, 'dismiss', None)


def hold(f, *cmds, seconds=1.5):
    """Both trainers hold a choice of the shared panel: the same one, or one each."""
    f.tick_dialogue()
    for j in (0, 1):
        for _ in range(4):
            if f.panel[j] and not f.joint(j):  # still reading something else
                f.act(j, 'dismiss', None)
                f.tick_dialogue()
        if f.panel[j]:
            f.act(j, 'pledge', [f.panel[j][1], None])  # let go of the last one
    for _ in range(round(seconds/.1)):
        for j in (0, 1):
            if f.panel[j] and f.joint(j):
                f.act(j, 'pledge', [f.panel[j][1], cmds[j % len(cmds)]])
        f.tick(.1)


def answer(f, i, cmd):
    """Trainer i chooses; a question for both is held by both."""
    if cmd in (f.joint(i) or ()):
        return hold(f, cmd)
    f.act(i, 'resolve', [f.actions(i)['ticket'], cmd])
