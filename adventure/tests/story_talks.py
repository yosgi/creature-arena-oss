"""Finds the talks that the stories open by themselves, from their source (test_unread_talks.py).

A story that opens a talk by itself has mostly written down already that it was told. If the
connection breaks then, nobody would ever read it, so each of these talks is listed in `once` or, with
a reason, in `again` of its story. A talk opened because the player pressed its place is not looked at:
there the key comes in as an argument of a hook.
"""
import ast
import importlib
from pathlib import Path

SERVER = Path(__file__).resolve().parents[1]/'server'


# Opens the talk of a person in a gym, whom the player pressed: none of the talks of a story.
PRESSED = {'gym_arrive'}


class Unclear(Exception):
    """The key of a talk cannot be told from the source."""


def functions(tree):
    return [n for n in ast.walk(tree) if isinstance(n, ast.FunctionDef)]


def params(node):
    return [a.arg for a in (*node.args.args, *node.args.kwonlyargs)]


def called(node):
    return node.func.attr if isinstance(node.func, ast.Attribute) else getattr(node.func, 'id', None)


def is_panel(node):
    return (isinstance(node, ast.Subscript) and isinstance(node.value, ast.Attribute)
            and node.value.attr == 'panel')


def local_values(func, name):
    """What is put into a local name of this function."""
    for node in ast.walk(func):
        targets = ([(t, node.value) for t in node.targets] if isinstance(node, ast.Assign) else
                   [(node.target, node.iter)] if isinstance(node, (ast.For, ast.comprehension)) else [])
        for target, value in targets:
            if any(isinstance(n, ast.Name) and n.id == name and isinstance(n.ctx, ast.Store) for n in ast.walk(target)):
                yield value


def texts(value):
    if isinstance(value, str):
        return {value}
    if isinstance(value, (tuple, list, set, frozenset, dict)):
        return set().union(*map(texts, value))
    return set()


class Source:
    def __init__(self, name, tree, names):
        self.name, self.tree, self.names = name, tree, names  # names: the module's own, name -> value

    def keys(self, expr, func, seen=()):
        """(texts it can be, arguments of func it can come from)."""
        found, args = set(), set()
        # The test of `a if test else b` is no key.
        stack = [expr]
        while stack:
            node = stack.pop()
            if isinstance(node, ast.IfExp):
                stack += [node.body, node.orelse]
            elif isinstance(node, ast.Constant):
                found |= texts(node.value)
            elif isinstance(node, ast.Name):
                if node.id in seen:
                    continue
                values = list(local_values(func, node.id))
                if values:
                    for value in values:
                        more = self.keys(value, func, (*seen, node.id))
                        found |= more[0]
                        args |= more[1]
                elif node.id in params(func):
                    args.add(node.id)
                else:
                    found |= texts(self.names.get(node.id))
            elif isinstance(node, ast.Subscript) and isinstance(node.slice, ast.Constant) \
                    and isinstance(node.slice.value, str):
                args.add(node.slice.value)  # kept in a dict under the name of the argument
            elif not isinstance(node, ast.Attribute):  # what an object holds is not told by its name
                stack += list(ast.iter_child_nodes(node))
        return found, args


def modules():
    for folder in ('stories', 'activities'):
        for path in sorted((SERVER/folder).glob('*.py')):
            names = dict(vars(importlib.import_module(folder+'.'+path.stem)))
            yield Source(folder+'/'+path.name, ast.parse(path.read_text(encoding='utf-8')), names)


def opened(sources, talks, marks=()):
    """{talk: where a story opens it}. talks: every key that is a talk; marks: marks on a result that
    open the talk they name (Episode.results)."""
    sources = list(sources)
    # function -> its arguments that become the key of a panel
    openers = {'tide_open': {'key'}, 'tell_team': {'key'}, 'owe_talk': {'key'}, 'open_talk': {'key'}}
    places = {'tide_open': ['i', 'key'], 'tell_team': ['i', 'key', 'free', 'tell'], 'owe_talk': ['i', 'key'],
              'open_talk': ['i', 'key']}
    for source in sources:
        for func in functions(source.tree):
            places[func.name] = params(func)[params(func)[:1] == ['self']:]
    found = {}
    # mark on a result -> (source, hook, name of the argument that gets the value of the mark)
    hooks = {}
    for source in sources:
        for node in ast.walk(source.tree):
            if isinstance(node, ast.keyword) and node.arg == 'results' and isinstance(node.value, ast.Dict):
                for mark, hook in zip(node.value.keys, node.value.values):
                    if isinstance(mark, ast.Constant) and isinstance(hook, ast.Lambda) and len(params(hook)) == 3:
                        hooks[mark.value] = source, hook, params(hook)[2]

    def names_talk(mark):
        """Whether the value of this mark becomes the key of a panel. A number, such as how often a
        battle was lost, does not: the hook opens its talk by name. Yes when the hook is not here."""
        if mark not in hooks:
            return True
        source, hook, arg = hooks[mark]
        return any(arg in source.keys(expr, hook)[1] for expr, _ in uses(source, hook))

    def uses(source, func):
        """Every (expression that becomes the key of a panel, line) in this function."""
        if getattr(func, 'name', None) in PRESSED:
            return
        for node in ast.walk(func):
            if isinstance(node, ast.Assign):
                for target in node.targets:
                    if is_panel(target) and isinstance(node.value, ast.Tuple):
                        yield node.value.elts[0], node.lineno
                    if (isinstance(target, ast.Subscript) and isinstance(target.slice, ast.Constant)
                            and target.slice.value in marks and names_talk(target.slice.value)):
                        yield node.value, node.lineno
            elif isinstance(node, ast.Call) and called(node) in openers:
                name = called(node)
                if name == 'tell_team' and isinstance(node.args[3], ast.Lambda):
                    continue  # the lambda opens it, under another name
                given = dict(zip(places[name], node.args), **{k.arg: k.value for k in node.keywords if k.arg})
                for arg in openers[name]:
                    if arg in given:
                        yield given[arg], node.lineno

    changed = True
    while changed:
        changed = False
        for source in sources:
            for func in functions(source.tree):
                for expr, line in uses(source, func):
                    keys, args = source.keys(expr, func)
                    if isinstance(expr, ast.Constant) and expr.value in (None, True):
                        continue
                    where = '%s:%d' % (source.name, line)
                    if not keys & talks and not args:
                        raise Unclear('%s: which talk is opened here?' % where)
                    for key in keys & talks:
                        found.setdefault(key, where)
                    for arg in args:
                        # an argument of this function, or of the one that keeps it in a dict
                        for name in [func.name] if arg in params(func) else [
                                f.name for f in functions(source.tree) if arg in params(f)]:
                            if arg not in openers.setdefault(name, set()):
                                openers[name].add(arg)
                                changed = True
    return found
