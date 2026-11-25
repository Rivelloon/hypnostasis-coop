"""Read-only verification of the actual unencrypted Godot v2 pack inputs."""
import hashlib,struct
from pathlib import Path
from common import safe_relative,sha,write,below

def verify(pack,inputs,evidence):
 pack=Path(pack);size=pack.stat().st_size;checked={};entries={}
 with pack.open('rb') as f:
  header=struct.unpack('<6IQ16I',f.read(96))
  if header[0]!=0x43504447 or header[1]!=2:raise ValueError('Expected Godot PCK v2')
  if header[5]!=0:raise ValueError('Encrypted/unsupported PCK flags')
  base=header[6];count=struct.unpack('<I',f.read(4))[0]
  if count>1000000:raise ValueError('Unreasonable resource count')
  for _ in range(count):
   length=struct.unpack('<I',f.read(4))[0]
   if length>65536:raise ValueError('Unreasonable resource path')
   name=f.read(length).rstrip(b'\0').decode('utf-8');safe_relative(name)
   offset,n=struct.unpack('<QQ',f.read(16));md5=f.read(16).hex();flags=struct.unpack('<I',f.read(4))[0]
   if name in entries or base+offset+n>size:raise ValueError('Duplicate/truncated resource')
   entries[name]=(offset,n,md5,flags)
  for name,digest in inputs.items():
   safe_relative(name);offset,n,md5,flags=entries[name]
   if flags!=0:raise ValueError('Encrypted resource: '+name)
   f.seek(base+offset);raw=f.read(n)
   if hashlib.sha256(raw).hexdigest()!=digest or hashlib.md5(raw).hexdigest()!=md5:raise ValueError('Packed input differs: '+name)
   p=below(Path(evidence)/'packed_inputs',name);p.parent.mkdir(parents=True,exist_ok=True);p.write_bytes(raw)
   checked[name]={'sha256':digest,'md5':md5,'size':n}
 result={'pck_sha256':sha(pack),'resource_count':count,'verified_actual_pck_inputs':checked}
 write(Path(evidence)/'packed_verification.json',result);return result
