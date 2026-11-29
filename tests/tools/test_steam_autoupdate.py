"""Installed-entry handshake tests. Disposable .local game only; never invokes Steam URI.
Uses a fake network worker to exercise the real engine/autoload and keeps exact logs.
The optional real-network stage is separate from these deterministic cases.
"""
import argparse,hashlib,json,os,pathlib,subprocess,time
ROOT=pathlib.Path(__file__).resolve().parents[2]
def digest(p):
 with p.open('rb') as f:return hashlib.file_digest(f,'sha256').hexdigest()
def main():
 ap=argparse.ArgumentParser();ap.add_argument('--game',type=pathlib.Path,required=True);ap.add_argument('--bundle',type=pathlib.Path,required=True);ap.add_argument('--output',type=pathlib.Path,required=True);a=ap.parse_args()
 game=a.game.resolve();bundle=a.bundle.resolve();out=a.output.resolve()
 assert game.is_relative_to(ROOT/'.local') and out.is_relative_to(ROOT/'.local') and not out.exists()
 out.mkdir();env=os.environ.copy();env.update(APPDATA=str(out/'profile'),LOCALAPPDATA=str(out/'profile'),TEMP=str(out/'temp'),TMP=str(out/'temp'))
 (out/'temp').mkdir();(out/'profile').mkdir();sentinel=out/'profile'/'existing-save-sentinel';sentinel.write_bytes(b'Existing save must remain unchanged')
 before=digest(sentinel)
 install=subprocess.run([str(bundle/'tools/SteamLauncher.exe'),'--apply-update',str(game),'--result',str(out/'install.json')],env=env,timeout=240)
 assert install.returncode==0,(out/'install.json').read_text()
 marker=game.parent/'.hypnostasis-coop-steam.json';original=marker.read_bytes();record=json.loads(original)
 source=r'''
using System;using System.IO;using System.Threading;using System.Diagnostics;using System.Web.Script.Serialization;
class FakeWorker {
 static string Arg(string[] a,string k){return a[Array.IndexOf(a,k)+1];}
 static void Main(string[] a){
 var j=new JavaScriptSerializer();string mode=Environment.GetEnvironmentVariable("COOP_FAKE_MODE"), token=Arg(a,"--token"), reply=Arg(a,"--reply"), ack=Arg(a,"--ack");
 File.WriteAllText(Environment.GetEnvironmentVariable("COOP_FAKE_ARGS"),j.Serialize(a));
 if(mode=="progress"){
  File.WriteAllText(reply,j.Serialize(new {token=token,status="downloading",percent=37}));
  for(int i=0;i<150 && !File.Exists(ack+".observed");i++)Thread.Sleep(50);
  File.WriteAllText(reply,j.Serialize(new {token=token,status="verifying"}));
  for(int i=0;i<150 && !File.Exists(ack+".verified");i++)Thread.Sleep(50);
 }
 if(mode=="exit")return;
 if(mode=="ack_unwritable")Directory.CreateDirectory(ack);
 string status=(mode=="ready"||mode=="wrong_nonce"||mode=="ack_unwritable")?"ready":"continue";
 File.WriteAllText(reply,j.Serialize(new {token=mode=="wrong_nonce"?"incorrect":token,status=status,message="fixture"}));
 if(mode=="ready"||mode=="wrong_nonce") {
  var timer=Stopwatch.StartNew();while(!File.Exists(ack)&&timer.ElapsedMilliseconds<20000)Thread.Sleep(50);
  if(File.Exists(ack))File.Copy(ack,Environment.GetEnvironmentVariable("COOP_FAKE_ACK"),true);
 }
 }
}
'''
 (out/'FakeWorker.cs').write_text(source,encoding='utf-8');fake=out/'FakeWorker.exe'
 csc=pathlib.Path(os.environ['WINDIR'])/'Microsoft.NET/Framework64/v4.0.30319/csc.exe'
 subprocess.run([str(csc),'/nologo','/target:winexe','/reference:System.Web.Extensions.dll','/out:'+str(fake),str(out/'FakeWorker.cs')],check=True)
 fakehash=digest(fake);fakepath=game.parent/('.hypnostasis-coop-updater-'+fakehash+'.exe');fakepath.write_bytes(fake.read_bytes())
 record.update(updater_file=fakepath.name,updater_sha256=fakehash);marker.write_text(json.dumps(record),encoding='utf-8')
 checks=[]
 try:
  for mode in ['continue','ready','wrong_nonce','exit','ack_unwritable','progress']:
   env.update(COOP_FAKE_MODE=mode,COOP_FAKE_ARGS=str(out/(mode+'-args.json')),COOP_FAKE_ACK=str(out/(mode+'-ack.json')))
   started=time.monotonic()
   observer=['--script',str(ROOT/'tests/tools/observe_update_progress.gd')] if mode=='progress' else []
   env['COOP_EXPECTED_TAG']=record['release_tag']
   r=subprocess.run([str(game),'--headless','--audio-driver','Dummy','--max-fps','60','--quit-after','1200' if observer else '240',*observer,'--','--coop-auto-update-test','--coop-disable-achievements'],env=env,cwd=game.parent,stdout=subprocess.PIPE,stderr=subprocess.PIPE,timeout=50)
   text=r.stdout.decode('utf-8',errors='replace');err=r.stderr.decode('utf-8',errors='replace');(out/(mode+'.stdout.log')).write_text(text,encoding='utf-8');(out/(mode+'.stderr.log')).write_text(err,encoding='utf-8')
   assert r.returncode==0 and 'COOP_AUTO_UPDATE checking' in text,(mode,text,err)
   assert 'SCRIPT ERROR' not in text+err and 'Parse Error' not in text+err,(mode,err)
   assert '--no-steam-restart' in json.loads((out/(mode+'-args.json')).read_text()),mode
   if mode=='ready':
    for _ in range(100):
     if (out/'ready-ack.json').exists():break
     time.sleep(.05)
    assert 'COOP_AUTO_UPDATE exit_for_update' in text and json.loads((out/'ready-ack.json').read_text())['status']=='update'
   elif mode=='wrong_nonce':
    for _ in range(100):
     if (out/'wrong_nonce-ack.json').exists():break
     time.sleep(.05)
    assert 'exit_for_update' not in text and json.loads((out/'wrong_nonce-ack.json').read_text())['status']=='cancel'
   else:assert 'COOP_AUTO_UPDATE continue' in text and 'exit_for_update' not in text
   if mode=='progress':
    assert 'PASS download percent, verification stage and installed lobby version' in text,(text,err)
   assert digest(sentinel)==before
   checks.append({'mode':mode,'pass':True,'seconds':round(time.monotonic()-started,2)})
   print('PASS',mode,flush=True)
 finally:
  marker.write_bytes(original)
  if fakepath.exists() and digest(fakepath)==fakehash:fakepath.unlink()
 result={'pass':True,'checks':checks,'save_sentinel_unchanged':digest(sentinel)==before,'actual_steam_ui':False,'scope':'real installed entry and autoload, fake network worker; ready exits actual game, invalid nonce cannot trigger update, process death releases menu','product_patch_sha256':record['patch_sha256']}
 (out/'result.json').write_text(json.dumps(result,indent=2),encoding='utf-8');print(json.dumps(result))
if __name__=='__main__':main()
