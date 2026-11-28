"""Compare a locally extracted original source tree with the reviewed reward registry.

No game assets are distributed. New source paths or changed bytes require review;
this scanner is a coverage check, not proof of runtime reward correctness.
"""
import argparse
import hashlib
import json
import re
from pathlib import Path

PATTERN = re.compile(r'\.give_item(?:_data)?\s*\(|get_event_loot\s*\(')
SPAWNERS = {'scripts/puzzle_rabbit.gd', 'scripts/events/event_spawn.gd',
            'scripts/random_item_spawner.gd', 'scripts/props/prop_antique_chest.gd',
            'scripts/mp/world/event_spawn_mp.gd',
            'scripts/vgui/inventory/inventory_item_data.gd'}


def scan(root):
    rows = {}
    for path in sorted(root.rglob('*.gd')):
        text = path.read_text(encoding='utf-8')
        name = path.relative_to(root).as_posix()
        if PATTERN.search(text) or name in SPAWNERS:
            rows[name] = hashlib.sha256(text.encode('utf-8')).hexdigest()
    return rows


def compare(actual, registry):
    expected = registry['sources']
    return {'unclassified': sorted(set(actual)-set(expected)),
            'missing': sorted(set(expected)-set(actual)),
            'changed': sorted(k for k in set(actual)&set(expected)
                              if actual[k] != expected[k]['original_text_sha256'])}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--source-dir', type=Path, required=True)
    parser.add_argument('--registry', type=Path,
                        default=Path(__file__).resolve().parents[2]/'metadata/reward-source-policy-26923420.json')
    args = parser.parse_args()
    registry = json.loads(args.registry.read_text(encoding='utf-8'))
    actual = scan(args.source_dir)
    result = compare(actual, registry)
    result['source_count'] = len(actual)
    result['pass'] = not any(result[k] for k in ('unclassified', 'missing', 'changed'))
    print(json.dumps(result, ensure_ascii=False, indent=2))
    raise SystemExit(0 if result['pass'] else 1)


if __name__ == '__main__':
    main()
