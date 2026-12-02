"""Check frozen source identity and handoff files, without launching the game."""
import argparse,ast,hashlib,json,re,subprocess
from pathlib import Path
from urllib.parse import unquote

ROOT=Path(__file__).resolve().parents[1]

def check_release_consistency(version, errors):
    """Reject stale current-release sentinels; historical compatibility stays allowed."""
    checks = {
        'patch/scripts/coop/mod_version.gd': [
            ('GAME_BUILD', r'^const GAME_BUILD\s*:?=\s*"([^"]+)"', 'game_build'),
            ('ORIGINAL_SHA256', r'^const ORIGINAL_SHA256\s*:?=\s*"([^"]+)"', 'original_sha256'),
        ],
        'tools/build_local.py': [
            ('GAME_BUILD', r'^GAME_BUILD\s*=\s*"([^"]+)"', 'game_build'),
            ('EXPECTED_SHA256', r'^EXPECTED_SHA256\s*=\s*"([^"]+)"', 'original_sha256'),
            ('INDEX_SHA256', r'^INDEX_SHA256\s*=\s*"([^"]+)"', 'index_sha256'),
            ('default index build', r'--index[^\n]*metadata/game-index-(\d+)\.json', 'game_build'),
        ],
        'installer/windows/tools/LocalBuilder.cs': [
            ('OriginalHash', r'^\s*public const string OriginalHash\s*=\s*"([^"]+)"', 'original_sha256'),
            ('IndexHash', r'^\s*public const string IndexHash\s*=\s*"([^"]+)"', 'index_sha256'),
            ('audited resource count', r'^\s*if\s*\(rows\.Count\s*!=\s*(\d+)\)', 'original_resource_count'),
            ('manifest game_build', r'\\"game_build\\":\\"(\d+)\\"', 'game_build'),
        ],
        'installer/windows/steam/SteamInstaller.cs': [
            ('EngineHash', r'^\s*public const string EngineHash\s*=\s*"([^"]+)"', 'engine_sha256'),
            ('currentBuild', r'^\s*bool currentBuild\s*=\s*Value\(m, "game_build"\)\s*==\s*"(\d+)"', 'game_build'),
        ],
    }
    count = 0
    def verify(path, field, actual, key):
        nonlocal count
        count += 1
        expected = str(version[key])
        if actual != [expected]:
            errors.append(f'Release mismatch: {path}: {field}: expected {expected} '
                          f'from metadata/game-version.json[{key}], found {actual or "missing/unrecognized declaration"}')
    for path, fields in checks.items():
        try: text = (ROOT/path).read_text(encoding='utf-8-sig')
        except OSError as exc:
            errors.append(f'Release check cannot read {path}: {exc}'); continue
        for field, pattern, key in fields:
            verify(path, field, re.findall(pattern, text, re.M), key)
    path = 'patch/scripts/util.gd'
    try: text = (ROOT/path).read_text(encoding='utf-8-sig')
    except OSError as exc:
        errors.append(f'Release check cannot read {path}: {exc}'); return count
    body = re.search(r'^func _coop_is_verified_release_build\([^)]*\)[^\n]*\n(.*?)(?=^func |\Z)', text, re.M|re.S)
    pattern = r'^\s*"' + re.escape(str(version['game_build'])) + r'":\s*\n\s*return original_sha\s*==\s*"([^"]+)"'
    verify(path, '_coop_is_verified_release_build current build/hash',
           re.findall(pattern, body.group(1), re.M) if body else [], 'original_sha256')
    return count

def main():
    ap=argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--allow-product-changes',action='store_true',help='Report changes from the immutable evidence baseline; never rewrites it.')
    a=ap.parse_args();errors=[]
    paths=subprocess.check_output(['git','ls-files','--cached','--others','--exclude-standard','-z'],cwd=ROOT).decode().split('\0')
    files=sorted({ROOT/p for p in paths if p and (ROOT/p).is_file()})
    lock=json.loads((ROOT/'metadata/production-lock.json').read_text(encoding='utf-8'))
    current={p.relative_to(ROOT/'patch').as_posix():hashlib.sha256(p.read_bytes()).hexdigest() for p in (ROOT/'patch').rglob('*') if p.is_file()}
    migration=json.loads((ROOT/'metadata/checkpoint-26923420.json').read_text(encoding='utf-8'))
    p0=json.loads((ROOT/'metadata/p0-26923420.json').read_text(encoding='utf-8'))
    slot3=json.loads((ROOT/'metadata/sewer-slot3-26923420.json').read_text(encoding='utf-8'))
    accepted={**lock['files'],**migration['changed_sources_from_26898169'],**p0['changed_sources_from_checkpoint'],**slot3['changed_sources_from_p0']}
    changed=sorted(k for k in current.keys()|accepted.keys() if current.get(k)!=accepted.get(k))
    if changed and not a.allow_product_changes:errors.append('Product differs from frozen evidence: '+', '.join(changed))
    if lock['source_count']!=len(lock['files']):errors.append('Invalid frozen source count')
    version=json.loads((ROOT/'metadata/game-version.json').read_text(encoding='utf-8'))
    index=ROOT/f"metadata/game-index-{version['game_build']}.json"
    if hashlib.sha256(index.read_bytes()).hexdigest()!=version['index_sha256']:errors.append('Audited game index hash changed')
    if len(json.loads(index.read_text(encoding='utf-8')))!=version['original_resource_count']:errors.append('Wrong indexed resource count')
    release_checks=check_release_consistency(version,errors)
    banned={'.exe','.dll','.pck','.bin','.save','.dmp','.log','.zip','.pyc','.cache'}
    personal=re.compile(r'(?i)[A-Z]:[/\\]Users[/\\](?!<|YOUR|Example)[^/\\\s]+')
    secrets=re.compile(r'(?:gh[pousr]_[A-Za-z0-9]{25,}|github_pat_[A-Za-z0-9_]{30,}|-----BEGIN (?:RSA |EC |OPENSSH )?PRIVATE KEY-----)')
    for p in files:
        rel=p.relative_to(ROOT).as_posix()
        if p.is_symlink():errors.append('Symlink: '+rel)
        if p.suffix.lower() in banned:errors.append('Binary/private output: '+rel)
        if p.stat().st_size>10_000_000:errors.append('Unexpected large file: '+rel)
        try:content=p.read_text(encoding='utf-8-sig')
        except UnicodeDecodeError:errors.append('Not reviewed UTF-8 text: '+rel);continue
        if personal.search(content):errors.append('Personal machine path: '+rel)
        if secrets.search(content):errors.append('Possible credential: '+rel)
        try:
            if p.suffix=='.json':json.loads(content)
            if p.suffix=='.py':ast.parse(content,filename=rel)
        except (ValueError,SyntaxError) as e:errors.append(rel+': '+str(e))
        if p.suffix=='.md':
            for match in re.finditer(r'(?<!!)\[[^\]\n]*\]\(([^)\n]+)\)',content):
                target=match.group(1).split(' "',1)[0].strip('<>');target=unquote(target.split('#')[0])
                if not target or re.match(r'^[a-zA-Z][\w+.-]*:',target):continue
                dest=(ROOT/target.lstrip('/')) if target.startswith('/') else p.parent/target
                if not dest.exists():errors.append('Broken link '+rel+': '+target)
    report={'status':'FAIL' if errors else 'PASS','reviewed_files':len(files),'frozen_sources':len(lock['files']),'current_sources':len(current),'release_consistency_checks':release_checks,'changed_product_files':changed,'errors':errors,'scope':'Static only; no game, GDScript parser or runtime launched'}
    print(json.dumps(report,ensure_ascii=False,indent=2))
    return bool(errors)

if __name__=='__main__':raise SystemExit(main())
