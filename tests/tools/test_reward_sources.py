import unittest
from audit_reward_sources import compare, scan
import tempfile
from pathlib import Path


class RewardCoverageTests(unittest.TestCase):
    def test_new_changed_and_removed_entries_require_review(self):
        registry = {'sources': {'old': {'original_text_sha256': 'a'},
                                'changed': {'original_text_sha256': 'b'}}}
        self.assertEqual(compare({'changed': 'c', 'new': 'd'}, registry),
                         {'unclassified': ['new'], 'missing': ['old'], 'changed': ['changed']})

    def test_exact_reviewed_sources_pass(self):
        self.assertEqual(compare({'a': '1'}, {'sources': {'a': {'original_text_sha256': '1'}}}),
                         {'unclassified': [], 'missing': [], 'changed': []})


class DynamicRewardCoverageTests(unittest.TestCase):
    def test_direct_spawners_and_inventory_drop_are_not_missed(self):
        with tempfile.TemporaryDirectory() as directory:
            root=Path(directory)
            paths=['scripts/props/prop_antique_chest.gd','scripts/mp/world/event_spawn_mp.gd','scripts/vgui/inventory/inventory_item_data.gd']
            for rel in paths:
                target=root/rel;target.parent.mkdir(parents=True,exist_ok=True)
                target.write_text('extends Node\nfunc create():\n\tvar item = scene.instantiate()\n',encoding='utf-8')
            self.assertEqual(set(scan(root)),set(paths))
