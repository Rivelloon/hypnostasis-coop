using System;
using System.IO;
using System.Linq;
using System.Text;
using System.Collections.Generic;
using System.Diagnostics;
using System.Threading;
using System.Threading.Tasks;
using System.Web.Script.Serialization;
using System.IO.Compression;
using System.Windows.Forms;

public static class SteamBridgeWorker {
    public const string CompatibilityAsset = "compatibility.json";
    public class Compatibility { public string release_tag, game_build, original_sha256; public int bridge_protocol; }
    public class Active { public string kind, release_tag, game_build, original_sha256, native_sha256, patch_sha256, pack, pack_sha256, bundle, worker_sha256; }
    public class LaunchRecord { public string file, previous, installed; }
    static readonly Encoding Utf8 = new UTF8Encoding(false,true);
    static JavaScriptSerializer Json() { return new JavaScriptSerializer {MaxJsonLength=32*1024*1024}; }
    public static string Home { get {return Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),"HypnostasisCoopLauncher");} }
    public static string Bundle { get {return Path.GetFullPath(Path.Combine(AppDomain.CurrentDomain.BaseDirectory,".."));} }
    public static string Hash(string p) {return CoopLocalBuilder.HashFile(p);}
    public static string SteamBuild(string game) {
        for(string dir=Path.GetDirectoryName(game);!String.IsNullOrEmpty(dir);dir=Path.GetDirectoryName(dir)) {
            if(!String.Equals(Path.GetFileName(dir),"steamapps",StringComparison.OrdinalIgnoreCase))continue;
            string file=Path.Combine(dir,"appmanifest_3611760.acf");if(!File.Exists(file))return "";
            string text=File.ReadAllText(file);var build=System.Text.RegularExpressions.Regex.Matches(text,"\"buildid\"\\s+\"([0-9]+)\"",System.Text.RegularExpressions.RegexOptions.IgnoreCase);
            if(build.Count!=1)throw new IOException("Steam 版本记录不完整，请完成游戏更新后重试。");return build[0].Groups[1].Value;
        }return "";
    }
    static string NativeHash(string game) {
        var rows=new List<string[]>();foreach(string file in Directory.GetFiles(Path.GetDirectoryName(game)).OrderBy(p=>Path.GetFileName(p),StringComparer.Ordinal))if(Path.GetExtension(file).Equals(".dll",StringComparison.OrdinalIgnoreCase)||Path.GetFileName(file)=="steam_appid.txt")rows.Add(new[]{Path.GetFileName(file),Hash(file)});
        using(var h=System.Security.Cryptography.SHA256.Create())return BitConverter.ToString(h.ComputeHash(Utf8.GetBytes(Json().Serialize(rows)))).Replace("-","").ToLowerInvariant();
    }
    static bool Matches(Active a,string hash,string build,string native) {return a!=null&&a.original_sha256==hash&&(build==""||a.game_build==build)&&a.native_sha256==native;}
    public static void NoLinks(string path) {for(string p=Path.GetFullPath(path);!String.IsNullOrEmpty(p);p=Path.GetDirectoryName(p))if((File.Exists(p)||Directory.Exists(p))&&(File.GetAttributes(p)&FileAttributes.ReparsePoint)!=0)throw new IOException("不支持链接目录："+p);}
    public static string Child(string root,string rel) {
        if(String.IsNullOrEmpty(rel)||Path.IsPathRooted(rel)||rel.Split('/','\\').Any(x=>x==".."||x=="."||x==""))throw new IOException("安装路径无效。");
        string p=Path.GetFullPath(Path.Combine(root,rel));if(!p.StartsWith(Path.GetFullPath(root).TrimEnd('\\')+"\\",StringComparison.OrdinalIgnoreCase))throw new IOException("安装路径越界。");NoLinks(p);return p;
    }
    public static T Read<T>(string file) {return Json().Deserialize<T>(File.ReadAllText(file,Utf8));}
    public static void Atomic(string file,object value) {AtomicText(file,Json().Serialize(value));}
    public static void AtomicText(string file,string text) {
        NoLinks(file);string stage=file+".new-"+Guid.NewGuid().ToString("N");
        try {using(var stream=new FileStream(stage,FileMode.CreateNew,FileAccess.Write,FileShare.None)) {var bytes=Utf8.GetBytes(text);stream.Write(bytes,0,bytes.Length);stream.Flush(true);}if(File.Exists(file))File.Replace(stage,file,null);else File.Move(stage,file);}
        finally {if(File.Exists(stage))File.Delete(stage);}
    }
    public static Dictionary<string,object> ValidateBundle(string bundle) {
        NoLinks(bundle);var m=Read<Dictionary<string,object>>(Path.Combine(bundle,"package.json"));SteamLauncher.ParseTag(Convert.ToString(m["release_tag"]));
        if(Convert.ToString(m["kind"])!="HypnostasisCoop.SourceBundle.v1")throw new IOException("安装包格式不支持。");
        foreach(var entry in (Dictionary<string,object>)m["files"])if(Hash(Child(bundle,entry.Key))!=Convert.ToString(entry.Value))throw new IOException("安装文件校验失败："+entry.Key);
        return m;
    }
    static string CopyBundle(string root,string bundle,Dictionary<string,object> manifest) {
        string name=Convert.ToString(manifest["release_tag"])+"-"+Hash(Path.Combine(bundle,"package.json")).Substring(0,16);
        string target=Child(root,"bundles/"+name);Directory.CreateDirectory(Child(root,"bundles"));
        if(Directory.Exists(target)) {if(Hash(Path.Combine(target,"package.json"))!=Hash(Path.Combine(bundle,"package.json")))throw new IOException("已有安装缓存不匹配。");ValidateBundle(target);return target;}
        string stage=target+".staging-"+Guid.NewGuid().ToString("N");Directory.CreateDirectory(stage);
        try {
            foreach(var entry in (Dictionary<string,object>)manifest["files"]) {string dest=Child(stage,entry.Key);Directory.CreateDirectory(Path.GetDirectoryName(dest));File.Copy(Child(bundle,entry.Key),dest,false);}
            File.Copy(Path.Combine(bundle,"package.json"),Path.Combine(stage,"package.json"));ValidateBundle(stage);Directory.Move(stage,target);return target;
        } finally {if(Directory.Exists(stage))DeleteOwnedTree(stage);}
    }
    // Only our unique staging directory, or a manifest-verified owned bundle.
    static void DeleteOwnedTree(string root) {NoLinks(root);foreach(string d in Directory.GetDirectories(root)){NoLinks(d);DeleteOwnedTree(d);}foreach(string f in Directory.GetFiles(root)){NoLinks(f);File.Delete(f);}Directory.Delete(root,false);}
    static void EnsureHome(string root) {
        NoLinks(root);Directory.CreateDirectory(root);string owner=Path.Combine(root,"owner.json");
        if(File.Exists(owner)) {if(Read<Dictionary<string,object>>(owner)["kind"].ToString()!="HypnostasisCoop.Bridge.v1")throw new IOException("维护目录不属于本 Mod。");}
        else {if(Directory.EnumerateFileSystemEntries(root).Any())throw new IOException("维护目录已存在其他内容，未覆盖。");Atomic(owner,new{kind="HypnostasisCoop.Bridge.v1"});}
    }
    public static Active Prepare(string root,string game,string bundle,Action<string> log) {
        EnsureHome(root);var manifest=ValidateBundle(bundle);
        string steamBuild=SteamBuild(game);if(steamBuild!=""&&steamBuild!=Convert.ToString(manifest["game_build"]))throw new IOException("Steam 游戏版本与安装包不符，请下载适配版。");
        if(Convert.ToString(manifest["original_sha256"])!=CoopLocalBuilder.OriginalHash || Convert.ToString(manifest["release_tag"])!="coop-v"+SteamCoopInstaller.ReleaseVersion)throw new IOException("构建器与安装包版本不一致。");
        string source=game;
        if(Hash(game)!=CoopLocalBuilder.OriginalHash) {
            string backup=game+".coop-original";
            if(Hash(game)==SteamCoopInstaller.EngineHash && File.Exists(Path.Combine(Path.GetDirectoryName(game),".hypnostasis-coop-steam.json")) && File.Exists(backup) && Hash(backup)==CoopLocalBuilder.OriginalHash)source=backup;
            else throw new IOException("请先在 Steam 更新游戏；此安装包适配的原游戏版本与本机不符。");
        }
        string installed=CopyBundle(root,bundle,manifest), name=Path.GetFileName(installed);
        Directory.CreateDirectory(Child(root,"runtimes"));string runtime=Child(root,"runtimes/"+name), pack=Path.Combine(runtime,"hypnostasis_coop.pck");
        Dictionary<string,object> build;
        if(!Directory.Exists(runtime)) {log("正在从本机正版资源构建联机包，原游戏文件保持不变…");build=Json().Deserialize<Dictionary<string,object>>(CoopLocalBuilder.Install(source,installed,runtime));Atomic(Path.Combine(runtime,"bridge-pack.json"),build);}
        else {build=Read<Dictionary<string,object>>(Path.Combine(runtime,"bridge-pack.json"));if(Hash(pack)!=Convert.ToString(build["pck_sha256"]))throw new IOException("已有联机缓存损坏，请移开提示的缓存目录后重装："+runtime);}
        if(Convert.ToString(Read<Dictionary<string,object>>(Path.Combine(runtime,"build.json"))["native_sha256"])!=NativeHash(game))throw new IOException("原游戏组件与缓存不匹配，请使用适配版本重新构建。");
        if(Hash(source)!=CoopLocalBuilder.OriginalHash)throw new IOException("构建期间原游戏发生变化，请等待 Steam 更新完毕后再试。");
        return new Active {kind="HypnostasisCoop.BridgeActive.v1",release_tag=Convert.ToString(manifest["release_tag"]),game_build=Convert.ToString(manifest["game_build"]),original_sha256=CoopLocalBuilder.OriginalHash,
            native_sha256=NativeHash(game),patch_sha256=Convert.ToString(build["patch_sha256"]),pack="runtimes/"+name+"/hypnostasis_coop.pck",pack_sha256=Convert.ToString(build["pck_sha256"]),bundle="bundles/"+name,worker_sha256=Hash(Path.Combine(installed,"tools/SteamLauncher.exe"))};
    }
    public static void Activate(string root,Active a) {
        if(Hash(Child(root,a.pack))!=a.pack_sha256 || Hash(Child(root,a.bundle+"/tools/SteamLauncher.exe"))!=a.worker_sha256)throw new IOException("安装提交前校验失败。");
        string old=Path.Combine(root,"active.json");if(File.Exists(old) && Read<Active>(old).pack!=a.pack)AtomicText(Path.Combine(root,"previous.json"),File.ReadAllText(old,Utf8));
        Atomic(old,a);Atomic(Path.Combine(root,"worker.json"),new SteamBridge.Pointer{kind="HypnostasisCoop.BridgeWorker.v1",protocol=1,worker=a.bundle+"/tools/SteamLauncher.exe",worker_sha256=a.worker_sha256});
    }
    public static void Prune(string root,Action<string> log) {
        // Keep current + one rollback generation. Never recursively delete unknown
        // files; old native/game versions can be retired by their recorded hashes.
        var keep=new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        foreach(string state in new[]{"active.json","previous.json"})if(File.Exists(Path.Combine(root,state)))keep.Add(Path.GetFileName(Read<Active>(Path.Combine(root,state)).bundle));
        string assembly=System.Reflection.Assembly.GetExecutingAssembly().Location;
        if(!String.IsNullOrEmpty(assembly))keep.Add(Path.GetFileName(Path.GetDirectoryName(Path.GetDirectoryName(assembly))));
        string runtimes=Path.Combine(root,"runtimes");if(!Directory.Exists(runtimes))return;
        foreach(string dir in Directory.GetDirectories(runtimes)) {
            if(keep.Contains(Path.GetFileName(dir)))continue;
            try {
                NoLinks(dir);string marker=Path.Combine(dir,".hypnostasis-coop-install.json"), record=Path.Combine(dir,"bridge-pack.json");
                if(!File.Exists(marker)||!File.Exists(record))continue;
                var m=Read<Dictionary<string,object>>(marker);
                if(Convert.ToString(m["kind"])!="HypnostasisCoop.LocalRuntime.v1" || !String.Equals(Convert.ToString(m["target"]),dir,StringComparison.OrdinalIgnoreCase))continue;
                var files=(Dictionary<string,object>)m["files"];
                if(Directory.GetDirectories(dir).Length!=0 || Directory.GetFiles(dir).Length!=files.Count+2)continue;
                if(files.Any(f=>Hash(Child(dir,f.Key))!=Convert.ToString(f.Value)))continue;
                foreach(string f in files.Keys)File.Delete(Child(dir,f));File.Delete(record);File.Delete(marker);Directory.Delete(dir,false);
                string bundle=Child(root,"bundles/"+Path.GetFileName(dir));
                if(Directory.Exists(bundle)) {var bm=ValidateBundle(bundle);if(Directory.GetFiles(bundle,"*",SearchOption.AllDirectories).Length==((Dictionary<string,object>)bm["files"]).Count+1)DeleteOwnedTree(bundle);}
                log("已清理过期联机缓存，保留当前和上一版。");
            } catch(Exception e) {log("过期缓存未清理，保留供检查："+e.Message);}
        }
    }
    public static void NotRunning(string game) {
        foreach(var p in Process.GetProcesses())using(p){string path=null;try{path=p.MainModule.FileName;}catch{}if(String.Equals(path,game,StringComparison.OrdinalIgnoreCase))throw new IOException("请先退出游戏。");}
    }
    public static void Install(string game,string bundle,string root,string steam,Action<string> log) {
        using(var gate=new Mutex(false,"Local\\HypnostasisCoopBridgeSession")){bool held=false;try{try{held=gate.WaitOne(0);}catch(AbandonedMutexException){held=true;}if(!held)throw new IOException("另一个联机会话或更新正在运行。");InstallCore(game,bundle,root,steam,log);}finally{if(held)gate.ReleaseMutex();}}
    }
    static void InstallCore(string game,string bundle,string root,string steam,Action<string> log) {
        game=Path.GetFullPath(game);root=Path.GetFullPath(root);NoLinks(game);NotRunning(game);SteamLaunchOptions.RequireClosed(steam);
        string[] configs=SteamLaunchOptions.Configs(steam);if(configs.Length==0)throw new IOException("请先登录 Steam，并启动一次原游戏到主菜单再退出。");
        EnsureHome(root);var prior=File.Exists(Path.Combine(root,"launch.json"))?Read<LaunchRecord[]>(Path.Combine(root,"launch.json")):new LaunchRecord[0];
        string bridge=Path.Combine(root,"SteamBridge.exe");var planned=new List<LaunchRecord>();
        foreach(string file in configs){NoLinks(file);string current=SteamLaunchOptions.Read(File.ReadAllText(file,Utf8));var old=prior.SingleOrDefault(x=>x.file==file);if(old!=null && current!=old.installed && current!=old.previous)throw new IOException("Steam 启动选项已被修改，请先恢复为安装时选项，或卸载旧维护入口后重试。");planned.Add(new LaunchRecord{file=file,previous=old==null?current:old.previous,installed=old==null?SteamLaunchOptions.Wrapped(bridge,current):old.installed});}
        var active=Prepare(root,game,bundle,log);SteamLaunchOptions.RequireClosed(steam);NotRunning(game);
        // All legacy variants are restored/cleaned by the existing validated migrator.
        if(File.Exists(Path.Combine(Path.GetDirectoryName(game),".hypnostasis-coop-steam.json")))SteamCoopInstaller.Uninstall(game,log);
        if(Hash(game)!=active.original_sha256)throw new IOException("原游戏未成功恢复，未设置启动选项。");
        string bridgeSource=Path.Combine(bundle,"tools/SteamBridge.exe");NoLinks(bridge);
        string bridgeRecord=Path.Combine(root,"bridge.json");
        if(File.Exists(bridge)) {
            if(!File.Exists(bridgeRecord) || Convert.ToString(Read<Dictionary<string,object>>(bridgeRecord)["sha256"])!=Hash(bridge))throw new IOException("固定启动入口被修改，请检查后重新安装。");
        } else {File.Copy(bridgeSource,bridge);Atomic(bridgeRecord,new{protocol=SteamBridge.Protocol,sha256=Hash(bridge)});}
        string uninstall=Path.Combine(root,"卸载联机Mod.cmd");
        string uninstallText="@echo off\r\nstart \"\" \"%~dp0SteamBridge.exe\" --uninstall\r\n";
        if(File.Exists(uninstall) && File.ReadAllText(uninstall)!=uninstallText)throw new IOException("卸载入口已被修改，未覆盖。");
        if(!File.Exists(uninstall))File.WriteAllText(uninstall,uninstallText,Encoding.ASCII);
        Activate(root,active);
        // Journal before editing; retry/uninstall can restore only our exact values.
        Atomic(Path.Combine(root,"launch.json"),planned.ToArray());
        var applied=new List<KeyValuePair<string,string>>();
        try {foreach(var rec in planned){SteamLaunchOptions.RequireClosed(steam);string before=File.ReadAllText(rec.file,Utf8), current=SteamLaunchOptions.Read(before);var old=prior.SingleOrDefault(x=>x.file==rec.file);if(current!=rec.previous && current!=(old==null?rec.previous:old.installed))throw new IOException("Steam 配置在安装期间变化，已停止。");AtomicText(rec.file,SteamLaunchOptions.Replace(before,rec.installed));applied.Add(new KeyValuePair<string,string>(rec.file,before));}}
        catch {foreach(var pair in applied.AsEnumerable().Reverse()) {string now=File.ReadAllText(pair.Key,Utf8);if(SteamLaunchOptions.Read(now)==planned.Single(x=>x.file==pair.Key).installed)AtomicText(pair.Key,SteamLaunchOptions.Replace(now,SteamLaunchOptions.Read(pair.Value)));}throw;}
        log("安装完成。请启动 Steam，直接点开始游戏；旧存档保留。以后原游戏更新后会先检查兼容 Mod。");
        Prune(root,log);
    }
    public static void Uninstall(string game,string root,Action<string> log, string steam=null) {
        if(steam==null)SteamLaunchOptions.RequireClosed();else SteamLaunchOptions.RequireClosed(steam);NotRunning(game);NoLinks(root);string journal=Path.Combine(root,"launch.json");
        if(File.Exists(journal)){var records=Read<LaunchRecord[]>(journal);foreach(var rec in records){NoLinks(rec.file);if(!File.Exists(rec.file))continue;string text=File.ReadAllText(rec.file,Utf8);if(SteamLaunchOptions.Read(text)==rec.installed)AtomicText(rec.file,SteamLaunchOptions.Replace(text,rec.previous));else log("启动选项已由用户更改，保留现状："+Path.GetFileName(Path.GetDirectoryName(rec.file)));}File.Delete(journal);}
        if(File.Exists(Path.Combine(Path.GetDirectoryName(game),".hypnostasis-coop-steam.json")))SteamCoopInstaller.Uninstall(game,log);
        log("已移除 Steam 联机启动入口，恢复原启动选项。存档未修改；维护缓存保留供重新安装复用。");
    }
    public static SteamLauncher.Release[] Releases() {using(var c=SteamLauncher.Connect())return Json().Deserialize<SteamLauncher.Release[]>(c.DownloadString("https://api.github.com/repos/Rivelloon/hypnostasis-coop/releases?per_page=100"));}
    public static Compatibility CompatibilityFor(SteamLauncher.Release r) {
        var asset=(r.assets??new SteamLauncher.AssetInfo[0]).SingleOrDefault(x=>x.name==CompatibilityAsset);if(asset==null)return null;
        string url="https://github.com/Rivelloon/hypnostasis-coop/releases/download/"+r.tag_name+"/"+CompatibilityAsset;
        if(asset.browser_download_url!=url || asset.size<1 || asset.size>16384)throw new IOException("兼容信息无效。");
        byte[] bytes;using(var c=SteamLauncher.Connect())bytes=c.DownloadData(url);
        string digest;using(var h=System.Security.Cryptography.SHA256.Create())digest="sha256:"+BitConverter.ToString(h.ComputeHash(bytes)).Replace("-","").ToLowerInvariant();
        if(bytes.Length!=asset.size || digest!=asset.digest)throw new IOException("兼容信息校验失败。");
        var m=Json().Deserialize<Compatibility>(Utf8.GetString(bytes));if(m.release_tag!=r.tag_name || !System.Text.RegularExpressions.Regex.IsMatch(m.original_sha256??"","^[0-9a-f]{64}$"))throw new IOException("兼容信息版本不一致。");return m;
    }
    public static void Extract(string zip,string target) {
        Directory.CreateDirectory(target);
        using(var z=ZipFile.OpenRead(zip)) {long total=0;var names=new HashSet<string>(StringComparer.OrdinalIgnoreCase);foreach(var e in z.Entries){if(e.FullName.EndsWith("/"))continue;total+=e.Length;if(total>128*1024*1024 || !names.Add(e.FullName))throw new IOException("更新包文件清单异常。");string dest=Child(target,e.FullName);Directory.CreateDirectory(Path.GetDirectoryName(dest));e.ExtractToFile(dest,false);}}
    }
    public static Active Update(string root,string game,Action<string> log) {
        return UpdateCore(root,game,log,Releases,CompatibilityFor,delegate(SteamLauncher.AssetInfo asset,string zip){using(var c=SteamLauncher.Connect())c.DownloadFile(asset.browser_download_url,zip);});
    }
    // Transport is injectable for isolated real-archive/build tests. Production
    // always uses the fixed public GitHub endpoints above; no user URL overrides.
    public static Active UpdateCore(string root,string game,Action<string> log,Func<SteamLauncher.Release[]> catalog,Func<SteamLauncher.Release,Compatibility> metadata,Action<SteamLauncher.AssetInfo,string> download) {
        string hash=Hash(game),build=SteamBuild(game),native=NativeHash(game);Active current=File.Exists(Path.Combine(root,"active.json"))?Read<Active>(Path.Combine(root,"active.json")):null;
        SteamLauncher.Release found=null;Compatibility compat=null;
        try {
            log("正在检查与本机游戏匹配的联机版本…");
            foreach(var r in catalog().Where(x=>!x.draft&&!x.prerelease&&x.tag_name!=null&&x.tag_name.StartsWith("coop-v")).OrderByDescending(x=>SteamLauncher.ParseTag(x.tag_name))) {
                if(Matches(current,hash,build,native) && SteamLauncher.ParseTag(r.tag_name)<=SteamLauncher.ParseTag(current.release_tag))break;
                var m=metadata(r);if(m!=null&&m.original_sha256==hash&&(build==""||m.game_build==build)){found=r;compat=m;break;}
            }
        }catch(Exception e){log("更新检查未完成："+e.Message);if(!Matches(current,hash,build,native))throw new IOException("游戏版本已变化，暂时无法取得兼容 Mod。请联网后重试；未启动不兼容版本。",e);}
        if(found==null){if(!Matches(current,hash,build,native))throw new IOException("原游戏已更新，目前没有找到适配版本。请等待维护者发布后再次从 Steam 启动，无需删档或重装。");return current;}
        if(compat.bridge_protocol>SteamBridge.Protocol)throw new IOException("新版需要升级固定启动入口，请使用最新的一键安装包。");
        string temp=Child(root,"download-"+Guid.NewGuid().ToString("N"));Directory.CreateDirectory(temp);
        try {
            var asset=SteamLauncher.SelectAsset(found);string zip=Path.Combine(temp,"update.zip"), bundle=Path.Combine(temp,"bundle");log("正在下载 "+found.tag_name+"…");
            download(asset,zip);SteamLauncher.VerifyArchive(zip,asset);Extract(zip,bundle);
            var m=ValidateBundle(bundle);if(Convert.ToString(m["release_tag"])!=found.tag_name || Convert.ToString(m["original_sha256"])!=hash || Convert.ToString(m["game_build"])!=compat.game_build)throw new IOException("下载版本与兼容信息不一致。");
            log("正在准备新版联机包，请稍候…");string report=Path.Combine(temp,"prepared.json");
            using(var process=Process.Start(new ProcessStartInfo(Path.Combine(bundle,"tools/SteamLauncher.exe"),"--bridge-prepare "+SteamBridge.Quote(root)+" "+SteamBridge.Quote(game)+" "+SteamBridge.Quote(report)){UseShellExecute=false,CreateNoWindow=true})) {process.WaitForExit();if(process.ExitCode!=0)throw new IOException(File.Exists(report)?File.ReadAllText(report):"新版构建未完成。");}
            var prepared=Read<Active>(report);if(!Matches(prepared,hash,build,native)||prepared.release_tag!=found.tag_name||Hash(game)!=hash||SteamBuild(game)!=build||NativeHash(game)!=native)throw new IOException("构建期间原游戏发生变化，未切换新版本。");
            Activate(root,prepared);return prepared;
        } catch(Exception e) {if(Matches(current,hash,build,native)) {log("更新未完成，继续原有效版本："+e.Message);return current;}throw;} finally {if(Directory.Exists(temp))DeleteOwnedTree(temp);}
    }
    public static Process StartGame(string root,string game,Active a,string[] forwarded) {
        NoLinks(game);NotRunning(game);if(a.kind!="HypnostasisCoop.BridgeActive.v1" || !Matches(a,Hash(game),SteamBuild(game),NativeHash(game)) || Hash(Child(root,a.pack))!=a.pack_sha256)throw new IOException("原游戏或联机包校验不匹配，请重新运行一键安装。");
        if(forwarded.Any(x=>x=="--main-pack"||x.StartsWith("--main-pack=")||x=="--path"||x.StartsWith("--path=")))throw new IOException("Steam 启动参数存在其他资源包，已停止以免加载错误版本。");
        var psi=new ProcessStartInfo(game,"--main-pack "+SteamBridge.Quote(Child(root,a.pack))+" "+String.Join(" ",forwarded.Select(SteamBridge.Quote))){UseShellExecute=false,WorkingDirectory=Path.GetDirectoryName(game)};
        psi.EnvironmentVariables["HYPNOSTASIS_COOP_RELEASE"]=a.release_tag;psi.EnvironmentVariables["HYPNOSTASIS_COOP_PATCH"]=a.patch_sha256;
        return Process.Start(psi);
    }
    public static int Run(string[] args) {
        Application.EnableVisualStyles();int result=1;
        using(var form=new Form{Text="Hypnostasis 联机启动维护",Width=520,Height=150,StartPosition=FormStartPosition.CenterScreen,FormBorderStyle=FormBorderStyle.FixedDialog,ControlBox=false}){
            var label=new Label{Left=15,Top=15,Width=480,Height=45,Text="正在检查游戏与联机版本…"};form.Controls.Add(label);form.Controls.Add(new ProgressBar{Left=15,Top=70,Width=480,Style=ProgressBarStyle.Marquee});
            form.Shown+=async delegate {try {await Task.Run(delegate {
                string root=Path.GetFullPath(args[1]),game=Path.GetFullPath(args[2]);
                using(var gate=new Mutex(false,"Local\\HypnostasisCoopBridgeSession")){bool held=false;try{try{held=gate.WaitOne(0);}catch(AbandonedMutexException){held=true;}if(!held)throw new IOException("另一个联机会话或更新正在运行。");
                    var a=Update(root,game,s=>form.BeginInvoke(new Action(()=>label.Text=s)));Prune(root,delegate(string s){});using(var p=StartGame(root,game,a,args.Skip(3).ToArray())) {form.BeginInvoke(new Action(()=>form.Hide()));p.WaitForExit();result=p.ExitCode;}
                }finally{if(held)gate.ReleaseMutex();}}
            });}catch(Exception e){MessageBox.Show(e.Message,"联机启动未完成");}finally{form.Close();}};Application.Run(form);
        }return result;
    }
}
