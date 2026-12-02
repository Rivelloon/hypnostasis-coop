"""Assemble a private overlay. Optional build calls the repository's local builder.

No game, parser or unit-test process is launched by this tool.
"""
import argparse,hashlib,shutil,subprocess,sys
from pathlib import Path
from common import TESTS,REPO,read,write,sha,below,tree_hashes
from fixture_project import add_private_autoload
from verify_pack import verify

def check_runtime_budget(runtime):
 root=REPO/'.local' if runtime.resolve().is_relative_to(REPO/'.local') else runtime.parent
 packages=[p for p in root.rglob('*.pck') if p.stat().st_size>100*1024*1024] if root.exists() else []
 if len(packages)>=3:raise ValueError('Three full runtimes already retained. Reuse exact inputs with --reuse-runtime, or retire a superseded runtime with retire_runtime.ps1 before building.')

def verify_reusable(runtime,inputs,game,evidence):
 from run_case import native_identity
 import json
 build=read(runtime/'build.json')
 if sha(game)!=build['original_sha256']:raise ValueError('Reuse game identity differs')
 fingerprint=hashlib.sha256(json.dumps([[k,v] for k,v in sorted(inputs.items())],ensure_ascii=False,separators=(',',':')).encode()).hexdigest()
 if fingerprint!=build['patch_sha256'] or set(build['overrides'])!=set(inputs)|{'coop_build_manifest.json'}:raise ValueError('Reuse requires exactly the same packaged inputs; rebuild changed sources')
 native_identity(runtime,runtime/'HypnostasisCoop.exe',build)
 natives={p.name:sha(p) for p in game.parent.iterdir() if p.is_file() and (p.suffix.lower()=='.dll' or p.name=='steam_appid.txt')}
 installed_native_fingerprint=hashlib.sha256(json.dumps([[k,v] for k,v in sorted(natives.items())],ensure_ascii=False,separators=(',',':')).encode()).hexdigest()
 if installed_native_fingerprint!=build['native_sha256'] or any(not (runtime/name).is_file() or sha(runtime/name)!=digest for name,digest in natives.items()):raise ValueError('Reuse installed native dependency differs')
 return verify(runtime/'hypnostasis_coop.pck',inputs,evidence)

def main():
 ap=argparse.ArgumentParser(description=__doc__)
 ap.add_argument('--production-patch',type=Path,default=REPO/'patch')
 ap.add_argument('--output',type=Path,required=True,help='New isolated overlay directory; never an installation')
 ap.add_argument('--diagnostic-overlay',type=Path,help='Optional tests/diagnostics/g (logging-only, default off)')
 ap.add_argument('--build-runtime',type=Path,help='Optionally build into a new local runtime; does not launch it')
 ap.add_argument('--reuse-runtime',type=Path,help='Verify and reuse an existing exact build; no package copy or game launch')
 ap.add_argument('--game',type=Path,help='Your legally installed original executable; required for --build-runtime')
 ap.add_argument('--index',type=Path,default=REPO/'metadata/game-index-27079425.json')
 a=ap.parse_args();src=a.production_patch.resolve();out=a.output.resolve()
 if out==src or out.is_relative_to(src) or src.is_relative_to(out):raise ValueError('Output must be separate from production source')
 if out.exists():raise FileExistsError('Use a new output directory')
 if a.build_runtime and (not a.game or a.build_runtime.exists()):raise ValueError('Build requires --game and new --build-runtime directory')
 if a.reuse_runtime and (a.build_runtime or not a.game):raise ValueError('Reuse requires --game and cannot be combined with --build-runtime')
 if a.build_runtime:check_runtime_budget(a.build_runtime)
 policy=read(TESTS/'launch_policy.json');production=tree_hashes(src)
 if not policy.get('product_fixes_authorized') and production!=policy['allowed_production_sources']:raise ValueError('Production differs from unchanged approved baseline. Review authorization before building test inputs.')
 manifest=read(TESTS/'drivers_manifest.json');private={}
 for rel,digest in manifest['files'].items():
  if rel not in ('coop_batch_map_cases.json','coop_source_audit_paths.json') and not (rel.startswith('scripts/coop/') and rel.endswith('.gd')):raise ValueError('Resource is not a private test driver; use explicit diagnostic overlay: '+rel)
  p=below(TESTS/'drivers',rel)
  if sha(p)!=digest:raise ValueError('Private driver changed without manifest revision: '+rel)
  if rel in production:raise ValueError('Private resource unexpectedly replaces product: '+rel)
  private[rel]=p.read_bytes()
 diagnostics={};diagnostic_meta=None
 if a.diagnostic_overlay:
  folder=a.diagnostic_overlay.resolve();diagnostic_meta=read(folder/'manifest.json')
  for rel,entry in diagnostic_meta['files'].items():
   p=below(folder/'patch',rel)
   if sha(p)!=entry['sha256']:raise ValueError('Diagnostic hash mismatch: '+rel)
   if entry['ancestor_kind']=='production':
    if production.get(rel)!=entry['ancestor_sha256']:raise ValueError('Diagnostic production ancestor mismatch: '+rel)
   elif entry['ancestor_kind']=='original-game-derived':
    if rel in production:raise ValueError('Original-derived diagnostic conflicts with a product override')
    if not a.game or sha(a.game)!=diagnostic_meta['original_game_sha256']:raise ValueError('Original-derived FS diagnostic requires exact --game identity even without building')
   else:raise ValueError('Unknown diagnostic ancestor')
   diagnostics[rel]=p.read_bytes()
 # Validate every insertion before creating output. Existing game services,
 # including original FS, must never be registered as private test autoloads.
 project=(src/'project.godot').read_bytes()
 for name,path in manifest['autoloads'].items():
  if not path.startswith('res://') or path.removeprefix('res://') not in private:raise ValueError('Autoload is not declared as a private resource: '+name)
  project=add_private_autoload(project,name,path)
 out.mkdir(parents=True);patch=out/'patch';shutil.copytree(src,patch)
 for rel,raw in {**private,**diagnostics}.items():
  p=below(patch,rel);p.parent.mkdir(parents=True,exist_ok=True);p.write_bytes(raw)
 (patch/'project.godot').write_bytes(project)
 # Regenerate against actual assembled inputs; do not claim historical audit count.
 paths=sorted('res://'+p.relative_to(patch).as_posix() for p in patch.rglob('*.gd'))
 write(patch/'coop_source_audit_paths.json',paths)
 inputs=tree_hashes(patch)
 write(out/'packaged_source_hashes.json',inputs);write(out/'production_source_hashes.json',production)
 write(out/'overlay_manifest.json',{'private_reference':'G-26898169','production_sources':production,'actual_inputs':inputs,'diagnostics_enabled':bool(diagnostics),'diagnostic_identity':diagnostic_meta,'status':'ASSEMBLED_NOT_RUN','historical_G_byte_replay':False})
 print('Assembled',len(inputs),'inputs:',out)
 if a.reuse_runtime:
  result=verify_reusable(a.reuse_runtime.resolve(),inputs,a.game.resolve(),out/'reuse_verification')
  write(out/'reused_runtime.json',{'runtime':str(a.reuse_runtime.resolve()),'pck_sha256':result['pck_sha256'],'status':'VERIFIED_NOT_RUN'})
  print('Verified existing runtime; no new package:',a.reuse_runtime)
 if a.build_runtime:
  subprocess.run([sys.executable,str(REPO/'tools/build_local.py'),'--game',str(a.game.resolve()),'--index',str(a.index.resolve()),'--patch',str(patch),'--runtime',str(a.build_runtime.resolve())],check=True)
if __name__=='__main__':main()
