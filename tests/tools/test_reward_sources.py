import unittest
from audit_reward_sources import compare


class RewardCoverageTests(unittest.TestCase):
    def test_new_changed_and_removed_entries_require_review(self):
        registry = {'sources': {'old': {'original_text_sha256': 'a'},
                                'changed': {'original_text_sha256': 'b'}}}
        self.assertEqual(compare({'changed': 'c', 'new': 'd'}, registry),
                         {'unclassified': ['new'], 'missing': ['old'], 'changed': ['changed']})

    def test_exact_reviewed_sources_pass(self):
        self.assertEqual(compare({'a': '1'}, {'sources': {'a': {'original_text_sha256': '1'}}}),
                         {'unclassified': [], 'missing': [], 'changed': []})
