"""显示名层：物种键（存档、战斗、规则都用它）和显示名分开。

field_data.FORMS 一直是「物种键 → 显示名」。这里在它上面叠一层覆盖表（display_names.json），
改名只改覆盖表；物种键不动，所以存档、对战、进化路线都不受影响。
"""
import json
from pathlib import Path

PATH = Path(__file__).resolve().parents[1]/'data/display_names.json'


def load(path=PATH):
    try:
        data = json.loads(path.read_text(encoding='utf-8'))
    except FileNotFoundError:
        return {}
    names = data.get('names', {}) if isinstance(data, dict) else {}
    return {k: v for k, v in names.items() if isinstance(k, str) and not k.startswith('_')
            and isinstance(v, str) and v}


OVERRIDES = load()


def apply(forms, overrides=None):
    """把覆盖表写进 forms（物种键 → 显示名）。只改已有物种的名字，不新增键。返回改了哪些键。"""
    overrides = OVERRIDES if overrides is None else overrides
    changed = [k for k in overrides if k in forms]
    for k in changed:
        forms[k] = overrides[k]
    return changed


def display_name(forms, key):
    """物种键 → 显示名；不认识的键原样返回。"""
    return forms.get(key, key)
