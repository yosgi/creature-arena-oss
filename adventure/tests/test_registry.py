import sys
import unittest
from dataclasses import replace
from pathlib import Path
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'server'))
from stories import registry  # noqa: E402


class Duplicates(unittest.TestCase):
    """Two stories that claim the same key must fail at startup, not replace each other."""

    def with_copy(self, **changes):
        first = registry.EPISODES[0]
        return patch.object(registry, 'EPISODES', (*registry.EPISODES, replace(first, **changes)))

    def test_same_key_in_a_table(self):
        for field in ('commands', 'results', 'foes', 'shares', 'legends', 'goals_over'):
            owner = next(e for e in registry.EPISODES if getattr(e, field))
            with self.subTest(field), self.with_copy(name='copy', **{field: getattr(owner, field)}):
                with self.assertRaisesRegex(ValueError, 'both claim ' + field):
                    registry._merged(field)

    def test_same_name_or_save_key(self):
        for field in ('name', 'save_key'):
            owner = next(e for e in registry.EPISODES if getattr(e, field))
            with self.subTest(field), self.with_copy(**{field: getattr(owner, field)}):
                with self.assertRaisesRegex(ValueError, 'Two episodes use the ' + field):
                    registry._check_unique(field)

    def test_every_episode_is_unique_today(self):
        for field in ('name', 'save_key', 'chapter'):
            registry._check_unique(field)


    def test_no_story_replaces_a_method_of_another(self):
        from field.wild import Field
        owner = {}
        for part in Field.__mro__:
            if part.__module__.startswith('stories.'):
                for name in (n for n in vars(part) if not n.startswith('__')):
                    self.assertNotIn(name, owner, (part.__module__, owner.get(name)))
                    owner[name] = part.__module__


if __name__ == '__main__':
    unittest.main()
