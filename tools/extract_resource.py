"""Read one indexed resource from the user's exact original game; no decryption key."""
import argparse,hashlib,json
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('--game',type=Path,required=True)
    p.add_argument('--resource',required=True,help='Exact res:// path from the audited index')
    p.add_argument('--output',type=Path,required=True,help='Local-only output, usually under .local/reference')
    a=p.parse_args();version=json.loads((ROOT/'metadata/game-version.json').read_text(encoding='utf-8'))
    index_path=ROOT / 'metadata' / ('game-index-' + version['game_build'] + '.json')
    assert hashlib.sha256(index_path.read_bytes()).hexdigest()==version['index_sha256']
    with a.game.open('rb') as game:
        if hashlib.file_digest(game,'sha256').hexdigest()!=version['original_sha256']:p.error('Game version differs; stop and audit the update.')
        entries=json.loads(index_path.read_text(encoding='utf-8'))
        name=a.resource.removeprefix('res://')
        row=next((row for row in entries if row['path'].removeprefix('res://')==name),None)
        if row is None:p.error('Resource not in the audited index.')
        if row['flags']!=0:p.error('Encrypted resources are not supported.')
        game.seek(row['offset']);raw=game.read(row['size'])
    if hashlib.md5(raw).hexdigest()!=row['md5']:p.error('Resource checksum mismatch.')
    a.output.parent.mkdir(parents=True,exist_ok=True)
    with a.output.open('xb') as target:target.write(raw)
    print('Extracted local resource bytes:',len(raw),'; binary resources remain binary.')
if __name__=='__main__':main()
