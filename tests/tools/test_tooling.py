"""Portable-tool tests; no engine or original assets.

python -m unittest discover -s tests/tools -p test_tooling.py
"""
import contextlib,hashlib,io,json,struct,tempfile,unittest
from pathlib import Path
from unittest.mock import patch
from common import TESTS,REPO,below,safe_relative,read,tree_hashes
from fixture_project import add_private_autoload
from verify_pack import verify
import run_case
import build_overlay

class ToolingTests(unittest.TestCase):
 def test_stable_executable_selection(self):
  with tempfile.TemporaryDirectory() as tmp:
   root=Path(tmp).resolve();config=root/'runner_config.json';runtime=root/'changing-runtime';stable=root/'stable'/'HypnostasisCoop.exe'
   self.assertEqual(run_case.select_executable(runtime,config=config),runtime/'HypnostasisCoop.exe')
   config.write_text(json.dumps({'stable_executable':str(stable)}),encoding='utf-8')
   self.assertEqual(run_case.select_executable(runtime,config=config),stable)
   self.assertEqual(run_case.select_executable(runtime,root/'explicit.exe',config),root/'explicit.exe')
   config.write_text('{"stable_executable":null}',encoding='utf-8')
   with self.assertRaisesRegex(ValueError,'Invalid stable_executable'):run_case.select_executable(runtime,config=config)
 def test_real_manifest_current_project_overlay_integration(self):
  production=tree_hashes(REPO/'patch');drivers=tree_hashes(TESTS/'drivers')
  manifest=read(TESTS/'drivers_manifest.json')
  self.assertEqual(production,read(TESTS/'launch_policy.json')['allowed_production_sources'])
  historical={name:entry['sha256'] for name,entry in manifest['unloaded_historical_artifacts'].items()}
  self.assertTrue(manifest['files'].keys().isdisjoint(historical))
  self.assertEqual(manifest['files'],drivers)
  for name,digest in historical.items():
   retained=below(TESTS/'diagnostics/g/patch',name)
   self.assertEqual(hashlib.sha256(retained.read_bytes()).hexdigest(),digest)
  self.assertNotIn('FS',manifest['autoloads'])
  self.assertNotIn('scripts/filesystem/fs.gd',manifest['files'])
  with tempfile.TemporaryDirectory() as tmp:
   output=Path(tmp)/'overlay';args=['build_overlay.py','--production-patch',str(REPO/'patch'),'--output',str(output)]
   with patch('sys.argv',args),patch.object(build_overlay.subprocess,'run',side_effect=AssertionError('No builder or engine allowed')),contextlib.redirect_stdout(io.StringIO()):build_overlay.main()
   assembled=read(output/'packaged_source_hashes.json');project=(output/'patch/project.godot').read_text(encoding='utf-8')
   self.assertFalse((output/'patch/scripts/filesystem/fs.gd').exists())
   self.assertNotIn('scripts/filesystem/fs.gd',assembled)
   self.assertEqual(project.splitlines().count('FS="*res://scripts/filesystem/fs.gd"'),1)
   for name,resource in manifest['autoloads'].items():self.assertEqual(project.splitlines().count(name+'="*'+resource+'"'),1)
   for rel,digest in production.items():
    if rel!='project.godot':self.assertEqual(assembled[rel],digest)
   for rel,digest in manifest['files'].items():
    if rel!='coop_source_audit_paths.json':self.assertEqual(assembled[rel],digest)
   self.assertFalse(read(output/'overlay_manifest.json')['diagnostics_enabled'])
  self.assertEqual(tree_hashes(REPO/'patch'),production)
  self.assertEqual(tree_hashes(TESTS/'drivers'),drivers)
 def test_invalid_autoload_rejected_before_creating_output(self):
  original_read=build_overlay.read;manifest=read(TESTS/'drivers_manifest.json')
  manifest['autoloads']['FS']='res://scripts/filesystem/fs.gd'
  def fixture_read(path):return manifest if Path(path).name=='drivers_manifest.json' else original_read(path)
  with tempfile.TemporaryDirectory() as tmp:
   output=Path(tmp)/'must-not-exist';args=['build_overlay.py','--production-patch',str(REPO/'patch'),'--output',str(output)]
   with patch('sys.argv',args),patch.object(build_overlay,'read',side_effect=fixture_read),self.assertRaisesRegex(ValueError,'not declared as a private resource'):build_overlay.main()
   self.assertFalse(output.exists())
 def test_default_plan_never_launches_or_writes(self):
  with tempfile.TemporaryDirectory() as tmp:
   root=Path(tmp);spec=root/'case.json';policy=root/'launch_policy.json'
   spec.write_text(json.dumps({'label':'readonly-plan','scope':'unit-test','members':[{'role':'host'}]}),encoding='utf-8')
   policy.write_text(json.dumps({'launch_allowed':False}),encoding='utf-8')
   args=['run_case.py','--spec',str(spec),'--runtime',str(root/'absent-runtime'),'--inputs',str(root/'absent-inputs'),'--output',str(root/'must-not-exist')]
   output=io.StringIO()
   with patch.object(run_case,'TESTS',root),patch('sys.argv',args),patch.object(run_case.subprocess,'Popen',side_effect=AssertionError('No process allowed')),patch.object(run_case,'verify',side_effect=AssertionError('No pack access in plan')),patch.object(run_case,'write',side_effect=AssertionError('No output writes allowed')),patch.object(Path,'mkdir',side_effect=AssertionError('No directory creation allowed')),contextlib.redirect_stdout(output):
    run_case.main()
   self.assertTrue(json.loads(output.getvalue())['not_executed'])
   self.assertFalse((root/'must-not-exist').exists())
   self.assertEqual(sorted(p.name for p in root.iterdir()),['case.json','launch_policy.json'])
 def test_execute_cannot_bypass_user_pause(self):
  with tempfile.TemporaryDirectory() as tmp:
   root=Path(tmp);spec=root/'case.json'
   spec.write_text(json.dumps({'label':'paused','scope':'unit-test','members':[{'role':'host'}]}),encoding='utf-8')
   (root/'launch_policy.json').write_text(json.dumps({'launch_allowed':False}),encoding='utf-8')
   args=['run_case.py','--spec',str(spec),'--execute','--allow-template']
   with patch.object(run_case,'TESTS',root),patch('sys.argv',args),patch.object(run_case.subprocess,'Popen',side_effect=AssertionError('No process allowed')),patch.object(run_case,'write',side_effect=AssertionError('No writes allowed')):
    with self.assertRaisesRegex(SystemExit,'paused'):run_case.main()
 def test_resource_traversal_is_rejected(self):
  for name in ['../secret','/absolute','C:/local','a/../../secret','a\\b']:
   with self.subTest(name=name),self.assertRaises(ValueError):safe_relative(name)
 def test_autoload_preserves_original_bytes(self):
  for nl in [b'\n',b'\r\n']:
   original=nl.join([b'config_version=5',b'[autoload]',b'G="*res://scripts/global.gd"',b'[rendering]',b''])
   result=add_private_autoload(original,'PrivateTest','res://scripts/coop/private_test.gd')
   self.assertEqual(result.replace(nl+b'PrivateTest="*res://scripts/coop/private_test.gd"'+nl,b'',1),original)
   with self.assertRaises(AssertionError):add_private_autoload(result,'PrivateTest','res://scripts/coop/private_test.gd')
 def make_pack(self,path,raw):
  name=b'scripts/test.gd';plen=(len(name)+3)//4*4;base=160
  with path.open('wb') as f:
   f.write(struct.pack('<6IQ16I',0x43504447,2,4,5,0,0,base,*([0]*16)))
   f.write(struct.pack('<I',1));f.write(struct.pack('<I',plen)+name+bytes(plen-len(name)))
   f.write(struct.pack('<QQ',0,len(raw))+hashlib.md5(raw).digest()+struct.pack('<I',0))
   f.write(bytes(base-f.tell()));f.write(raw)
 def test_pack_verifies_actual_bytes_and_extracts_exact_input(self):
  with tempfile.TemporaryDirectory() as tmp:
   root=Path(tmp);pack=root/'fixture.pck';raw=b'extends Node\n';self.make_pack(pack,raw)
   result=verify(pack,{'scripts/test.gd':hashlib.sha256(raw).hexdigest()},root/'evidence')
   self.assertEqual(result['resource_count'],1)
   self.assertEqual((root/'evidence/packed_inputs/scripts/test.gd').read_bytes(),raw)
 def test_pack_input_hash_mismatch_rejected(self):
  with tempfile.TemporaryDirectory() as tmp:
   root=Path(tmp);pack=root/'fixture.pck';self.make_pack(pack,b'changed')
   with self.assertRaises(ValueError):verify(pack,{'scripts/test.gd':'0'*64},root/'evidence')
 def test_pack_corruption_rejected(self):
  with tempfile.TemporaryDirectory() as tmp:
   root=Path(tmp);pack=root/'fixture.pck';raw=b'original';self.make_pack(pack,raw)
   with pack.open('r+b') as f:f.seek(-1,2);f.write(b'X')
   with self.assertRaises(ValueError):verify(pack,{'scripts/test.gd':hashlib.sha256(raw).hexdigest()},root/'evidence')
if __name__=='__main__':unittest.main()
