"""Real public GitHub check/update from isolated installed game; Steam relaunch disabled.
For update mode the already-updatable fixture's version/bundle markers are set older;
this tests the real downloader/installer handoff, NOT v1.0.1 acquiring autoload by magic.
"""
import argparse,hashlib,json,os,pathlib,subprocess,time
ROOT=pathlib.Path(__file__).resolve().parents[2]
def sha(p):
 with p.open('rb') as f:return hashlib.file_digest(f,'sha256').hexdigest()
def main():
 ap=argparse.ArgumentParser();ap.add_argument('--game',type=pathlib.Path,required=True);ap.add_argument('--output',type=pathlib.Path,required=True);ap.add_argument('--expect-update',action='store_true');ap.add_argument('--keep-installed-version',action='store_true',help='Exercise an actual older installed release without demoting fixture markers');a=ap.parse_args()
 game=a.game.resolve();out=a.output.resolve();assert game.is_relative_to(ROOT/'.local') and out.is_relative_to(ROOT/'.local') and not out.exists();out.mkdir();(out/'temp').mkdir();(out/'profile').mkdir()
 env=os.environ.copy();env.update(APPDATA=str(out/'profile'),LOCALAPPDATA=str(out/'profile'),TEMP=str(out/'temp'),TMP=str(out/'temp'))
 sentinel=out/'profile'/'existing-save-sentinel';sentinel.write_bytes(b'Existing saves are outside update transaction');savehash=sha(sentinel)
 marker=game.parent/'.hypnostasis-coop-steam.json';raw=marker.read_bytes();record=json.loads(raw);originalhash=sha(game.parent/'hypnostasis.exe.coop-original');packhash=sha(game.parent/'hypnostasis.pck')
 if a.expect_update and not a.keep_installed_version:
  record['release_tag']='coop-v1.0.0';record['bundle_sha256']='0'*64;marker.write_text(json.dumps(record),encoding='utf-8')
 run=subprocess.run([str(game),'--headless','--audio-driver','Dummy','--max-fps','60','--quit-after','3600' if a.expect_update else '1200','--','--coop-auto-update-test','--coop-disable-achievements'],env=env,cwd=game.parent,stdout=subprocess.PIPE,stderr=subprocess.PIPE,timeout=160)
 stdout=run.stdout.decode('utf-8',errors='replace');stderr=run.stderr.decode('utf-8',errors='replace');(out/'stdout.log').write_text(stdout,encoding='utf-8');(out/'stderr.log').write_text(stderr,encoding='utf-8')
 assert run.returncode==0 and 'COOP_AUTO_UPDATE checking' in stdout,(stdout,stderr)
 replies=list((out/'temp'/'HypnostasisCoopUpdater').glob('*/reply.json'));assert len(replies)==1,replies
 reply=replies[0]
 if a.expect_update:
  assert 'COOP_AUTO_UPDATE exit_for_update' in stdout,stdout
  deadline=time.monotonic()+240
  while time.monotonic()<deadline:
   r=json.loads(reply.read_text(encoding='utf-8'))
   if r['status'] in ['installed','failed','continue']:break
   time.sleep(.5)
  assert r['status']=='installed',r
  assert json.loads(marker.read_text(encoding='utf-8'))['release_tag']==r['message']
 else:
  r=json.loads(reply.read_text(encoding='utf-8'));assert r['status']=='continue' and r['message']=='',r
 assert sha(sentinel)==savehash and sha(game.parent/'hypnostasis.exe.coop-original')==originalhash
 result={'pass':True,'mode':'real_public_download_and_apply' if a.expect_update else 'real_public_latest_no_update','reply_status':r['status'],'installed_tag':json.loads(marker.read_text(encoding='utf-8'))['release_tag'],'save_sentinel_unchanged':True,'original_backup_unchanged':True,'pack_before':packhash,'pack_after':sha(game.parent/'hypnostasis.pck'),'actual_steam_ui':False,'steam_restart_disabled_in_fixture':True,'synthetic_older_version_marker':a.expect_update and not a.keep_installed_version,'previous_installed_tag':json.loads(raw)['release_tag']}
 (out/'result.json').write_text(json.dumps(result,indent=2),encoding='utf-8');print(json.dumps(result))
if __name__=='__main__':main()
