"""Portable standard-library helpers. Importing this module never starts a game."""
from pathlib import Path, PurePosixPath
import hashlib,json,re

TESTS=Path(__file__).resolve().parents[1]
REPO=TESTS.parent
def read(path):return json.loads(Path(path).read_text(encoding='utf-8-sig'))
def write(path,value):
 path=Path(path);path.parent.mkdir(parents=True,exist_ok=True)
 path.write_text(json.dumps(value,ensure_ascii=False,indent=2)+'\n',encoding='utf-8')
def sha(path):
 with Path(path).open('rb') as f:return hashlib.file_digest(f,'sha256').hexdigest()
def safe_relative(name):
 p=PurePosixPath(name)
 if not name or '\\' in name or ':' in name or p.is_absolute() or any(x in ('..','.') for x in p.parts):raise ValueError('Unsafe resource/profile path: '+name)
 return p
def below(root,name):
 safe_relative(name);root=Path(root).resolve();p=(root/name).resolve()
 if not p.is_relative_to(root):raise ValueError('Path escapes root: '+name)
 return p
def identifier(text):
 if not re.fullmatch('[A-Za-z0-9_-]+',text):raise ValueError('Unsafe identifier: '+text)
 return text
def tree_hashes(root):
 root=Path(root)
 if any(p.is_symlink() for p in root.rglob('*')):raise ValueError('Symlink not permitted in frozen input tree')
 return {p.relative_to(root).as_posix():sha(p) for p in sorted(root.rglob('*')) if p.is_file()}
