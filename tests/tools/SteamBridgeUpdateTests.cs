using System;
using System.IO;
using System.Linq;
using System.Collections.Generic;
using System.Web.Script.Serialization;
using System.IO.Compression;

public static class SteamBridgeUpdateTests {
    static readonly List<string> checks=new List<string>();
    static void Check(bool ok,string name){if(!ok)throw new Exception("FAIL: "+name);checks.Add(name);Console.WriteLine("PASS: "+name);}
    static void Refuses(Action action,string name){bool refused=false;try{action();}catch{refused=true;}Check(refused,name);}
    public static string Run(string root,string game,string zip,string installedState) {
        if(!Path.GetFullPath(root).StartsWith(Path.GetFullPath(".local")+"\\",StringComparison.OrdinalIgnoreCase))throw new IOException("Isolated .local fixture required");Directory.CreateDirectory(root);
        var json=new JavaScriptSerializer();var good=SteamBridgeWorker.Read<SteamBridgeWorker.Active>(installedState);
        SteamBridgeWorker.Atomic(Path.Combine(root,"owner.json"),new{kind="HypnostasisCoop.Bridge.v1"});
        // Prepared old bridge schema using the real previous Steam EXE identity.
        // This is not a historical released 1.0.7 build on the previous game.
        var old=json.Deserialize<SteamBridgeWorker.Active>(json.Serialize(good));
        old.original_sha256="d1549a15940eec6fb8ea9680334ad0751dc0d190a1bd5635a413fb520a523c14";
        old.game_build="27001800";old.bundle="bundles/previous-build-fixture";old.pack="runtimes/previous-build-fixture/hypnostasis_coop.pck";
        SteamBridgeWorker.Atomic(Path.Combine(root,"active.json"),old);
        string before=SteamBridgeWorker.Hash(Path.Combine(root,"active.json"));
        var asset=new SteamLauncher.AssetInfo{name="Hypnostasis-Coop-Steam-Windows.zip",size=new FileInfo(zip).Length,digest="sha256:"+SteamBridgeWorker.Hash(zip),browser_download_url="https://github.com/Rivelloon/hypnostasis-coop/releases/download/coop-v1.0.7/Hypnostasis-Coop-Steam-Windows.zip"};
        var release=new SteamLauncher.Release{tag_name="coop-v1.0.7",assets=new[]{asset}};
        var metadata=new SteamBridgeWorker.Compatibility{release_tag=release.tag_name,game_build=good.game_build,original_sha256=good.original_sha256,bridge_protocol=1};
        Action<string> log=Console.WriteLine;
        Action<SteamLauncher.AssetInfo,string> download=(a,p)=>File.Copy(zip,p);
        Refuses(()=>SteamBridgeWorker.UpdateCore(root,game,log,()=>new SteamLauncher.Release[0],r=>metadata,download),"updated original refuses old cached Mod when no compatible release exists");
        Check(SteamBridgeWorker.Hash(Path.Combine(root,"active.json"))==before,"no-compatible release preserves previous checkpoint pointer");
        Refuses(()=>SteamBridgeWorker.UpdateCore(root,game,log,()=>{throw new IOException("offline fixture");},r=>metadata,download),"offline after game update refuses incompatible launch");
        asset.digest="sha256:"+new string('0',64);
        Refuses(()=>SteamBridgeWorker.UpdateCore(root,game,log,()=>new[]{release},r=>metadata,download),"corrupt archive cannot replace prior installation");
        Check(SteamBridgeWorker.Hash(Path.Combine(root,"active.json"))==before,"failed download leaves active installation unchanged");
        asset.digest="sha256:"+SteamBridgeWorker.Hash(zip);
        var now=SteamBridgeWorker.UpdateCore(root,game,log,()=>new[]{release},r=>metadata,download);
        Check(now.original_sha256==good.original_sha256&&now.game_build==good.game_build,"new original matched to compatible release");
        Check(now.pack_sha256==good.pack_sha256&&SteamBridgeWorker.Hash(SteamBridgeWorker.Child(root,now.pack))==good.pack_sha256,"downloaded worker really builds identical product PCK");
        Check(SteamBridgeWorker.Read<SteamBridgeWorker.Active>(Path.Combine(root,"previous.json")).original_sha256==old.original_sha256,"previous-generation recovery metadata preserved");
        Check(!Directory.GetDirectories(root,"download-*").Any(),"temporary downloads removed after success and failures");
        var offline=SteamBridgeWorker.UpdateCore(root,game,log,()=>{throw new IOException("offline fixture");},r=>metadata,download);
        Check(offline.pack_sha256==now.pack_sha256,"offline with compatible cache continues current version");
        var foreign=new SteamLauncher.Release{tag_name="coop-v1.0.99",assets=new[]{asset}};
        var skip=SteamBridgeWorker.UpdateCore(root,game,log,()=>new[]{foreign,release},r=>new SteamBridgeWorker.Compatibility{release_tag=r.tag_name,original_sha256=new string('0',64),game_build="999",bridge_protocol=1},download);
        Check(skip.release_tag==now.release_tag,"newer release for another game version does not downgrade or replace compatible cache");
        string attack=Path.Combine(root,"traversal.zip"),target=Path.Combine(root,"extracted");
        if(File.Exists(attack))File.Delete(attack);
        using(var z=ZipFile.Open(attack,ZipArchiveMode.Create)){using(var w=new StreamWriter(z.CreateEntry("../escaped.txt").Open()))w.Write("no");}
        Refuses(()=>SteamBridgeWorker.Extract(attack,target),"archive path traversal refused");Check(!File.Exists(Path.Combine(root,"escaped.txt")),"archive cannot write outside extraction root");
        string retired=Path.GetFullPath(Path.Combine(root,"runtimes/retired-test"));Directory.CreateDirectory(retired);File.WriteAllText(Path.Combine(retired,"owned.pck"),"owned test cache");
        SteamBridgeWorker.Atomic(Path.Combine(retired,".hypnostasis-coop-install.json"),new{kind="HypnostasisCoop.LocalRuntime.v1",target=retired,files=new Dictionary<string,string>{{"owned.pck",SteamBridgeWorker.Hash(Path.Combine(retired,"owned.pck"))}}});
        SteamBridgeWorker.Atomic(Path.Combine(retired,"bridge-pack.json"),new{});
        string unowned=Path.Combine(root,"runtimes/unowned");Directory.CreateDirectory(unowned);File.WriteAllText(Path.Combine(unowned,"keep.txt"),"user file");
        SteamBridgeWorker.Prune(root,log);Check(!Directory.Exists(retired)&&File.Exists(Path.Combine(unowned,"keep.txt")),"pruning retires only verified owned old cache and preserves unknown files");
        return json.Serialize(new{pass=true,checks=checks,real_steam_network=false,transport="injected catalog and local exact release ZIP; real downloaded helper and real original build",active=now});
    }
}
