"""Display names on top of species keys. Saves, battles and rules use the key; field_data.FORMS
maps it to the shown name, and display_names.json can override that name. Renaming only touches
the override table, so saves and evolution lines are safe.
"""
import json
from pathlib import Path

PATH = Path(__file__).resolve().parents[2]/'data/display_names.json'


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
    """Apply the overrides to forms (species key -> name) and return the keys that changed. Only
    renames existing species, never adds one.
    """
    overrides = OVERRIDES if overrides is None else overrides
    changed = [k for k in overrides if k in forms]
    for k in changed:
        forms[k] = overrides[k]
    return changed


def display_name(forms, key):
    """Species key -> shown name; an unknown key is returned unchanged."""
    return forms.get(key, key)
