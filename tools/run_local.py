"""Launch a local runtime with a separate profile. Never changes Steam settings."""
import argparse,os,subprocess
from pathlib import Path

ROOT=Path(__file__).resolve().parents[1]
def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('--runtime',type=Path,default=ROOT/'.local/runtime')
    p.add_argument('--profile-root',type=Path,default=ROOT/'.local/profiles')
    p.add_argument('--profile',default='default')
    p.add_argument('--headless',action='store_true')
    p.add_argument('game_args',nargs=argparse.REMAINDER)
    a=p.parse_args()
    if not a.profile or any(c not in 'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-' for c in a.profile):p.error('Use a simple profile name.')
    runtime=a.runtime.resolve();profile=(a.profile_root/a.profile).resolve()
    if runtime==profile or runtime in profile.parents or profile in runtime.parents:p.error('Keep profile and runtime directories separate.')
    exe=runtime/'HypnostasisCoop.exe';pack=runtime/'hypnostasis_coop.pck'
    if not exe.is_file() or not pack.is_file():p.error('Build the runtime first.')
    for name in ['Roaming','Local','logs']:(profile/name).mkdir(parents=True,exist_ok=True)
    command=[str(exe),'--main-pack',str(pack),'--language','zh_CN','--log-file',str(profile/'logs/godot.log')]
    if a.headless:command+=['--headless']
    extra=a.game_args[1:] if a.game_args[:1]==['--'] else a.game_args
    if extra:command+=['--',*extra]
    env=dict(os.environ,APPDATA=str(profile/'Roaming'),LOCALAPPDATA=str(profile/'Local'))
    with (profile/'logs/process.log').open('wb') as output:
        child=subprocess.Popen(command,cwd=runtime,env=env,stdout=output,stderr=subprocess.STDOUT)
        print('Started owned game PID',child.pid,'profile',profile,flush=True)
        return child.wait()
if __name__=='__main__':raise SystemExit(main())
