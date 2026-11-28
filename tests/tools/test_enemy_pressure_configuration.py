"""Verify pressure references against the audited installed-game resource index."""
import json
import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]


class PressureReferences(unittest.TestCase):
    def test_exact_original_map_and_enemy_resources(self):
        index = json.loads((ROOT / 'metadata/game-index-26923420.json').read_text(encoding='utf-8'))
        available = {row['path'].removeprefix('res://') for row in index}
        rules = (ROOT / 'patch/scripts/coop/enemy_pressure_rules.gd').read_text(encoding='utf-8')
        references = re.findall(r'"(res://(?:scenes|entities/npc)/[^"]+)"', rules)
        self.assertGreater(len(references), 10)
        for reference in references:
            path = reference.removeprefix('res://')
            with self.subTest(resource=reference):
                self.assertTrue(path in available or path + '.remap' in available,
                                'Wrong extension or unavailable original resource')


if __name__ == '__main__':
    unittest.main()
