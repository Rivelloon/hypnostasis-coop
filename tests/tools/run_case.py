"""Explicit Windows case runner. Default is a non-executing plan, not a test.

Every run uses a new directory and per-endpoint APPDATA/LOCALAPPDATA. No installed
save, firewall rule, product source or Steam account setting is edited.
"""
import argparse,hashlib,json,os,shutil,subprocess,sys,time
from pathlib import Path
# A default plan must not even create import-cache files in the source tree.
sys.dont_write_bytecode=True
from common import TESTS,read,write,sha,below,identifier,tree_hashes
from verify_pack import verify

def native_identity(runtime,executable,build):
 if sha(executable)!=build['engine_sha256']:raise ValueError('Executable differs from built engine; no implicit header-equivalence override')
 rows=[]
 for p in sorted(runtime.iterdir()):
  if p.is_file() and (p.suffix.lower()=='.dll' or p.name=='steam_appid.txt'):
   digest=sha(p);other=executable.parent/p.name
   if not other.is_file() or sha(other)!=digest:raise ValueError('Executable dependency differs: '+p.name)
   rows.append([p.name,digest])
 fingerprint=hashlib.sha256(json.dumps(rows,ensure_ascii=False,separators=(',',':')).encode()).hexdigest()
 if not rows or fingerprint!=build['native_sha256']:raise ValueError('Native library fingerprint differs from build')
 return {'engine_sha256':sha(executable),'dependencies':dict(rows)}

def select_executable(runtime,explicit=None,config=TESTS.parent/'.local/runner_config.json'):
 # A machine-local stable entry keeps Windows' existing application permission.
 # native_identity still rejects a different engine or native dependency build.
 if explicit:return explicit.resolve()
 if config.is_file():
  value=read(config).get('stable_executable')
  if not isinstance(value,str) or not value.strip():raise ValueError('Invalid stable_executable in local runner config')
  return (TESTS.parent/Path(value)).resolve()
 return (runtime/'HypnostasisCoop.exe').resolve()

def main():
 ap=argparse.ArgumentParser(description=__doc__)
 ap.add_argument('--spec',type=Path,required=True)
 ap.add_argument('--runtime',type=Path)
 ap.add_argument('--inputs',type=Path,help='Overlay directory with packaged_source_hashes and production_source_hashes')
 ap.add_argument('--executable',type=Path,help='Stable locally built engine; defaults to runtime/HypnostasisCoop.exe')
 ap.add_argument('--output',type=Path,help='New private evidence directory')
 ap.add_argument('--profile-map',type=Path,help='Local JSON mapping external profile_input keys to complete Roaming directory paths')
 ap.add_argument('--profile-manifest',type=Path,help='Private profile fingerprints; requires its hash pinned in the reviewed case')
 ap.add_argument('--resume-from',type=Path,help='Completed local run supplying isolated profiles for a reviewed follow-up case')
 ap.add_argument('--execute',action='store_true',help='Still requires launch_policy authorization')
 ap.add_argument('--allow-template',action='store_true',help='Explicitly select a disabled historical/latest template; does not override user pause')
 ap.add_argument('--allow-native-debug',action='store_true',help='Explicit opt-in for spec debugger/attach diagnostics')
 a=ap.parse_args();spec=read(a.spec);identifier(spec['label']);policy=read(TESTS/'launch_policy.json')
 scoped=policy.get('reviewed_cases',{}).get(spec['label'],{})
 allowed=policy.get('launch_allowed') or (bool(scoped) and scoped.get('spec_sha256')==sha(a.spec))
 if not a.execute:
  print(json.dumps({'not_executed':True,'label':spec['label'],'scope':spec['scope'],'members':len(spec['members']),'driver_resources':spec.get('driver_resources',[]),'external_profile_required':spec.get('external_profile_required',False),'launch_allowed':bool(allowed),'historical_status':spec.get('historical_status'),'next_acceptance':spec.get('next_acceptance')},ensure_ascii=False,indent=2));return
 if not allowed:raise SystemExit('Tests remain paused by user. No process started.')
 if not spec.get('launch_enabled') and not a.allow_template:raise SystemExit('Template disabled. Review its scope and select explicitly with --allow-template.')
 if os.name!='nt':raise SystemExit('This native game runner is Windows-only')
 if not all([a.runtime,a.inputs,a.output]):raise SystemExit('--execute requires --runtime --inputs --output')
 runtime=a.runtime.resolve();inputs_dir=a.inputs.resolve();evidence=a.output.resolve()
 if evidence.exists():raise FileExistsError('Evidence directory must be new')
 if evidence.is_relative_to(runtime) or runtime.is_relative_to(evidence):raise ValueError('Evidence and runtime must be separate trees')
 production=read(inputs_dir/'production_source_hashes.json')
 if not policy.get('product_fixes_authorized') and production!=policy['allowed_production_sources']:raise ValueError('Unapproved production revision')
 inputs=read(inputs_dir/'packaged_source_hashes.json');build=read(runtime/'build.json')
 overlay=read(inputs_dir/'overlay_manifest.json')
 if overlay['actual_inputs']!=inputs or overlay['production_sources']!=production:raise ValueError('Overlay metadata differs from input manifests')
 diagnostics=overlay.get('diagnostic_identity') or {};diagnostic_files=diagnostics.get('files',{})
 for rel,digest in production.items():
  if rel=='project.godot':continue  # Private autoload insertion is recorded by the overlay builder.
  if inputs.get(rel)==digest:continue
  item=diagnostic_files.get(rel,{})
  if not overlay.get('diagnostics_enabled') or item.get('ancestor_kind')!='production' or item.get('ancestor_sha256')!=digest or inputs.get(rel)!=item.get('sha256'):raise ValueError('Packed product differs without reviewed logging-only overlay: '+rel)
 if '--batch-native-diagnostics' in spec.get('args',[]) and not overlay.get('diagnostics_enabled'):raise ValueError('Diagnostic case requires explicit diagnostic overlay; a command flag alone is insufficient')
 if str(build['game_build'])!=scoped.get('game_build','26898169'):raise ValueError('Templates need review for another game build')
 executable=select_executable(runtime,a.executable);native=native_identity(runtime,executable,build)
 profiles=read(a.profile_map) if a.profile_map else {}
 if a.profile_manifest and (scoped.get('spec_sha256')!=sha(a.spec) or spec.get('profile_manifest_sha256')!=sha(a.profile_manifest)):raise ValueError('Unreviewed private profile manifest')
 external=read(a.profile_manifest or TESTS/'external_profiles_manifest.json')
 seen=set();profile_sources={}
 if spec.get('resume_case') or a.resume_from:
  if not a.resume_from or not spec.get('resume_case'):raise ValueError('A resume case requires its recorded predecessor')
  previous=a.resume_from.resolve()
  if evidence.is_relative_to(previous):raise ValueError('Evidence must be outside the source run')
  source_spec=read(previous/'case_spec.json')
  if source_spec['label']!=spec['resume_case']:raise ValueError('Wrong predecessor')
  if not read(previous/'result.json')['pass']:
   # A longer campaign may stop after a valid, committed milestone. The
   # reviewed continuation pins both its result and its host slot bytes.
   host=next(m for m in spec['members'] if m['role']=='host')
   if scoped.get('spec_sha256')!=sha(a.spec) or not host.get('checkpoint_checks') or spec.get('resume_result_sha256')!=sha(previous/'result.json'):
    raise ValueError('Incomplete predecessor without a reviewed checkpoint')
  past=read(previous/'run.json')
  permitted_previous=spec.get('resume_previous_products',{}) if scoped.get('spec_sha256')==sha(a.spec) else {}
  # Cross-build save migration requires an explicitly reviewed, fingerprinted
  # predecessor; ordinary continuations still require the same original game.
  prior_original=spec.get('resume_previous_original_sha256') if scoped.get('spec_sha256')==sha(a.spec) else None
  if past['build']['original_sha256'] not in (build['original_sha256'],prior_original) or any(past['inputs'].get(k)!=inputs.get(k) and past['inputs'].get(k)!=permitted_previous.get(k,'') for k in production):raise ValueError('Predecessor game/product differs')
  roster=lambda case:{m['role']:m['identity'] for m in case['members']}
  if roster(source_spec)!=roster(spec):raise ValueError('Checkpoint roster identity changed')
  for role in roster(spec):
   source=previous/identifier(role)/'Roaming'
   if not source.is_dir():raise ValueError('Missing isolated profile')
   profile_sources[role]=source
 for member in spec['members']:
  role=identifier(member['role'])
  if role in seen:raise ValueError('Duplicate role')
  seen.add(role)
  if (member.get('native_debug') or member.get('native_attach_on')) and not a.allow_native_debug:raise ValueError('Historical debugger case requires explicit --allow-native-debug')
  key=member.get('profile_input')
  if key:
   expected=external[key];source=Path(profiles[key]).resolve()
   if not expected['files'] or tree_hashes(source)!=expected['files']:raise ValueError('Missing or mismatched complete original profile: '+key)
   if member['identity']!=expected['identity']:raise ValueError('Checkpoint roster identity changed')
   profile_sources[role]=source
 if not spec.get('required_markers'):raise ValueError('Case must define positive completion markers')
 evidence.mkdir(parents=True);shutil.copy2(a.spec,evidence/'case_spec.json');shutil.copy2(__file__,evidence/'run_executed.py')
 shutil.copy2(TESTS/'launch_policy.json',evidence/'launch_policy.json')
 packed=verify(runtime/'hypnostasis_coop.pck',inputs,evidence)
 meta={'scope':spec['scope'],'pck_sha256':packed['pck_sha256'],'inputs':inputs,'build':build,'native':native,'processes':[],'historical_case':spec.get('historical_case'),'claim':'new local attempt; not a replay unless every input/engine/profile matches historical evidence'}
 processes=[];handles=[];debuggers=[];terminated=[];timed_out=False;infrastructure_error=None;started=time.monotonic()
 startup=subprocess.STARTUPINFO();startup.dwFlags|=subprocess.STARTF_USESHOWWINDOW;startup.wShowWindow=0
 try:
  for member in spec['members']:
   role=member['role'];profile=evidence/role;roaming=profile/'Roaming'
   if role in profile_sources:shutil.copytree(profile_sources[role],roaming)
   else:roaming.mkdir(parents=True)
   for name in ['Local','logs']:(profile/name).mkdir()
   for check in member.get('checkpoint_checks',[]):
    checkpoint=below(roaming,check['path'])
    if sha(checkpoint)!=check['sha256']:raise ValueError('Checkpoint input hash mismatch')
    envelope=read(checkpoint)
    if hashlib.sha256(envelope['payload'].encode()).hexdigest()!=envelope['sha256']:raise ValueError('Checkpoint envelope checksum mismatch')
   command=[str(executable),'--main-pack',str(runtime/'hypnostasis_coop.pck'),'--max-fps','60','--language','zh_CN','--log-file',str(profile/'logs/godot.log')]
   if spec.get('verbose_engine',False):command+=['--verbose']
   if spec.get('mute_audio',False):command+=['--audio-driver','Dummy']
   command+=['--windowed','--position','32,32','--resolution','1280x720'] if member.get('gpu') else ['--headless']
   command+=['--','--coop-disable-achievements','--mp-port='+str(spec['port']),'--mp-player-id='+member['identity']]
   if member.get('connection',True):command+=['--host' if role=='host' else '--join=127.0.0.1']
   command+=spec.get('args',[])+member.get('args',[])
   if member.get('native_debug'):command=[sys.executable,str(TESTS/'tools/native_crash_capture.py'),'--dump-prefix',str(profile/'logs/native-crash'),'--']+command
   handle=(profile/'logs/process.log').open('wb');handles.append(handle)
   env=dict(os.environ,APPDATA=str(roaming),LOCALAPPDATA=str(profile/'Local'))
   process=subprocess.Popen(command,cwd=runtime,env=env,stdout=handle,stderr=subprocess.STDOUT,startupinfo=startup)
   processes.append((role,process));meta['processes'].append({'role':role,'pid':process.pid,'command':command});write(evidence/'run.json',meta)
   print('START',role,process.pid,flush=True)
  bad_exit=None;last_report=0
  while any(p.poll() is None for _,p in processes):
   for member,(role,process) in zip(spec['members'],processes):
    marker=member.get('native_attach_on')
    if marker and process.poll() is None and not any(r==role for r,_ in debuggers):
     log=(evidence/role/'logs/process.log').read_text(encoding='utf-8',errors='replace')
     if marker in log:
      h=(evidence/role/'logs/native-debug.log').open('wb');handles.append(h)
      d=subprocess.Popen([sys.executable,str(TESTS/'tools/native_crash_capture.py'),'--dump-prefix',str(evidence/role/'logs/native-crash'),'--attach-pid',str(process.pid)],stdout=h,stderr=subprocess.STDOUT,startupinfo=startup)
      debuggers.append((role,d));meta.setdefault('debuggers',[]).append({'role':role,'pid':d.pid,'target_pid':process.pid,'trigger':marker});write(evidence/'run.json',meta)
   elapsed=time.monotonic()-started
   if elapsed>spec.get('timeout',360):timed_out=True;break
   if elapsed-last_report>20:print('RUNNING',round(elapsed),[(r,p.poll()) for r,p in processes],flush=True);last_report=elapsed
   if any(p.poll() is not None and p.returncode!=0 for _,p in processes):
    if bad_exit is None:bad_exit=time.monotonic()
    if time.monotonic()-bad_exit>=3:break
   time.sleep(.25)
 except Exception as error:
  infrastructure_error=type(error).__name__+': '+str(error)
 finally:
  for role,process in processes:
   if process.poll() is None:
    terminated.append(role);process.terminate()
    try:process.wait(timeout=15)
    except subprocess.TimeoutExpired:process.kill();process.wait(timeout=5)
  for _,debugger in debuggers:
   try:debugger.wait(timeout=15)
   except subprocess.TimeoutExpired:debugger.terminate();debugger.wait(timeout=5)
  for handle in handles:handle.close()
 rows=[]
 for role,process in processes:
  log=evidence/role/'logs/process.log';raw=log.read_bytes();lines=raw.decode('utf-8',errors='replace').splitlines()
  errors=[l for l in lines if any(t in l for t in ['SCRIPT ERROR','Parse Error','Compile Error'])]
  missing=[m for m in spec['required_markers'] if not any(m in l for l in lines)]
  failures=[l for l in lines if any(t in l for t in spec.get('failure_markers',[]))]
  rows.append({'role':role,'exit_code':process.returncode,'pass':process.returncode==0 and role not in terminated and not errors and not missing and not failures,'errors':errors,'missing_markers':missing,'failures':failures,'checks':[l for l in lines if 'CHECK' in l and ('PASS' in l or 'FAIL' in l)],'engine_errors_for_review':[l for l in lines if l.startswith('ERROR:')],'log_sha256':sha(log)})
 passed=not infrastructure_error and not timed_out and len(rows)==len(spec['members']) and all(r['pass'] for r in rows)
 result={'pass':passed,'classification':'ASSERTIONS_PASSED_WITHIN_SCOPE' if passed else ('TOOL_OR_INFRASTRUCTURE_ERROR' if infrastructure_error else 'FAILED_OR_BLOCKED_REQUIRES_TRIAGE'),'infrastructure_error':infrastructure_error,'timed_out':timed_out,'terminated':terminated,'elapsed':round(time.monotonic()-started,2),'members':rows,'product_defect_confirmed':False}
 write(evidence/'result.json',result);print(json.dumps({k:v for k,v in result.items() if k!='members'},ensure_ascii=False));raise SystemExit(0 if passed else 2)
if __name__=='__main__':main()
