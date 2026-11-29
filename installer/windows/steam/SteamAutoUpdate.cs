using System;
using System.Diagnostics;
using System.IO;
using System.IO.Compression;
using System.Net;
using System.Threading;
using System.Threading.Tasks;
using System.Web.Script.Serialization;
using System.Windows.Forms;

// Invoked by the installed Mod before the menu becomes interactive. The game
// acknowledges a verified download, exits itself, and only then may files change.
public static class SteamAutoUpdate {
    public class Reply { public string token, status, message; public int percent = -1; }
    static JavaScriptSerializer Json() { return new JavaScriptSerializer(); }
    static string Arg(string[] args, string key) {
        int i = Array.IndexOf(args, key);
        if (i < 0 || i + 1 >= args.Length) throw new ArgumentException("Missing " + key);
        return args[i + 1];
    }
    public static void WriteReply(string file, string token, string status, string message) {
        WriteReply(file, token, status, message, -1);
    }
    static void WriteReply(string file, string token, string status, string message, int percent) {
        string stage = file + ".new";
        File.WriteAllText(stage, Json().Serialize(new Reply { token=token, status=status, message=message, percent=percent }));
        if (File.Exists(file)) File.Replace(stage, file, null); else File.Move(stage, file);
    }
    public static bool Acknowledged(string file, string token, string status) {
        if (!File.Exists(file)) return false;
        try { var r=Json().Deserialize<Reply>(File.ReadAllText(file)); return r.token==token && r.status==status; }
        catch (IOException) { return false; } catch (ArgumentException) { return false; }
    }
    public static bool CompatibleBundle(string bundle, string build) {
        var m=Json().Deserialize<System.Collections.Generic.Dictionary<string,object>>(File.ReadAllText(Path.Combine(bundle,"package.json")));
        return Convert.ToString(m["game_build"])==build;
    }
    static string Quote(string text) {
        if (text.Contains("\"") || text.EndsWith("\\")) throw new ArgumentException("Invalid path argument");
        return "\""+text+"\"";
    }
    public static int Apply(string[] args, bool elevated) {
        string game=Path.GetFullPath(Arg(args,"--apply-update"));
        string report=Arg(args,"--result");
        try {
            // Request elevation before touching an installed file, if needed.
            string probe=Path.Combine(Path.GetDirectoryName(game),".coop-write-"+Guid.NewGuid().ToString("N"));
            using (new FileStream(probe,FileMode.CreateNew,FileAccess.Write,FileShare.None,1,FileOptions.DeleteOnClose)) {}
            SteamCoopInstaller.Install(game,Path.GetFullPath(Path.Combine(AppDomain.CurrentDomain.BaseDirectory,"..")),delegate(string s) {});
            WriteReply(report,"","installed",""); return 0;
        } catch (UnauthorizedAccessException e) {
            WriteReply(report,"","failed",e.Message); return elevated ? 1 : 5;
        } catch (Exception e) { WriteReply(report,"","failed",e.Message); return 1; }
    }
    static void PruneSessions() {
        string root=Path.Combine(Path.GetTempPath(),"HypnostasisCoopUpdater");
        if (!Directory.Exists(root) || (File.GetAttributes(root)&FileAttributes.ReparsePoint)!=0) return;
        foreach (string folder in Directory.GetDirectories(root)) {
            if (!System.Text.RegularExpressions.Regex.IsMatch(Path.GetFileName(folder),"^[0-9a-f]{32}$") || (File.GetAttributes(folder)&FileAttributes.ReparsePoint)!=0 || Directory.GetLastWriteTimeUtc(folder)>DateTime.UtcNow.AddDays(-7)) continue;
            try {
                string[] files=Directory.GetFiles(folder); bool owned=Directory.GetDirectories(folder).Length==0;
                foreach (string f in files) if (Array.IndexOf(new[] {"SteamLauncher.exe","reply.json","reply.json.new","ack.json"},Path.GetFileName(f))<0 || (File.GetAttributes(f)&FileAttributes.ReparsePoint)!=0) owned=false;
                if (owned) { foreach (string f in files) File.Delete(f); Directory.Delete(folder); }
            } catch (IOException) {} catch (UnauthorizedAccessException) {}
        }
    }
    public static int Run(string[] args) {
        if (Array.IndexOf(args,"--no-steam-restart") >= 0) return RunCore(args, delegate {});
        // Keep a responsive indicator across the transition between the two game processes.
        Application.EnableVisualStyles();
        string stage = null;
        using (var context = new ApplicationContext())
        using (var timer = new System.Windows.Forms.Timer { Interval = 100 })
        using (var form = new Form { Text = "Hypnostasis 联机更新", Width = 420, Height = 120,
                StartPosition = FormStartPosition.CenterScreen, FormBorderStyle = FormBorderStyle.FixedDialog,
                ControlBox = false }) {
            var label = new Label { Left = 16, Top = 12, Width = 380, Height = 24 };
            form.Controls.Add(label);
            form.Controls.Add(new ProgressBar { Left = 16, Top = 42, Width = 370,
                Height = 16, Style = ProgressBarStyle.Marquee });
            var job = Task.Run(() => RunCore(args, s => Interlocked.Exchange(ref stage, s)));
            timer.Tick += delegate {
                if (job.IsCompleted) { timer.Stop(); context.ExitThread(); return; }
                var current = Volatile.Read(ref stage);
                if (current == null) return;
                label.Text = current;
                if (!form.Visible) form.Show();
            };
            timer.Start();
            Application.Run(context);
            return job.GetAwaiter().GetResult();
        }
    }
    static int RunCore(string[] args, Action<string> stage) {
        string game=Path.GetFullPath(Arg(args,"--game-start"));
        string reply=Arg(args,"--reply"), ack=Arg(args,"--ack"), skip=Arg(args,"--skip"), token=Arg(args,"--token");
        bool restart=Array.IndexOf(args,"--no-steam-restart")<0;
        string temp=null; bool gameExited=false;
        try {
            using (var process=Process.GetProcessById(Int32.Parse(Arg(args,"--pid")))) {
                if (!String.Equals(process.MainModule.FileName,game,StringComparison.OrdinalIgnoreCase)) throw new IOException("Game process differs.");
                PruneSessions();
                var installed=SteamCoopInstaller.InstalledState(game);
                var latest=SteamLauncher.Latest();
                if (SteamLauncher.ParseTag(latest.tag_name)<=SteamLauncher.ParseTag(Convert.ToString(installed["release_tag"]))) {
                    WriteReply(reply,token,"continue",""); return 0;
                }
                var asset=SteamLauncher.SelectAsset(latest);
                temp=Path.Combine(Path.GetTempPath(),"Hypnostasis-Coop-Update-"+Guid.NewGuid().ToString("N"));
                Directory.CreateDirectory(temp);
                string zip=Path.Combine(temp,"update.zip"), bundle=Path.Combine(temp,"bundle");
                WriteReply(reply,token,"downloading","正在下载并校验联机更新…");
                using (var client=SteamLauncher.Connect())
                using (var input=client.OpenRead(asset.browser_download_url))
                using (var output=File.Create(zip)) {
                    byte[] buffer = new byte[65536];
                    long total = 0;
                    int count, previous = -1;
                    while ((count = input.Read(buffer, 0, buffer.Length)) > 0) {
                        total += count;
                        if (total > asset.size) throw new InvalidDataException("下载超过发布包大小。");
                        output.Write(buffer, 0, count);
                        int percent = (int)(100 * total / asset.size);
                        if (percent != previous) {
                            if (Acknowledged(ack,token,"cancel")) return 0;
                            WriteReply(reply,token,"downloading","",percent);
                            previous = percent;
                        }
                    }
                }
                WriteReply(reply,token,"verifying","");
                SteamLauncher.VerifyArchive(zip,asset);
                ZipFile.ExtractToDirectory(zip,bundle);
                var manifest=Json().Deserialize<System.Collections.Generic.Dictionary<string,object>>(File.ReadAllText(Path.Combine(bundle,"package.json")));
                if (!manifest.ContainsKey("release_tag") || Convert.ToString(manifest["release_tag"])!=latest.tag_name) throw new IOException("发布标签与安装包版本不一致。");
                if (!CompatibleBundle(bundle,Convert.ToString(installed["game_build"]))) {
                    WriteReply(reply,token,"continue","新版 Mod 需要另一游戏版本；本次继续使用已安装版。"); return 0;
                }
                if (Acknowledged(ack,token,"cancel")) return 0;
                WriteReply(reply,token,"ready","更新已校验，正在退出并更新游戏…");
                var wait=Stopwatch.StartNew();
                while (!Acknowledged(ack,token,"update") && wait.ElapsedMilliseconds<30000) {
                    if (Acknowledged(ack,token,"cancel")) return 0;
                    Thread.Sleep(100);
                }
                if (!Acknowledged(ack,token,"update")) return 0;
                stage("更新已校验，正在安装联机版 " + latest.tag_name + "…");
                if (!process.WaitForExit(60000)) throw new IOException("游戏尚未退出，未修改安装文件。");
                gameExited=true;
                string result=Path.Combine(temp,"installed.json");
                string arguments="--apply-update "+Quote(game)+" --result "+Quote(result);
                int exit;
                using (var setup=Process.Start(new ProcessStartInfo(Path.Combine(bundle,"tools/SteamLauncher.exe"),arguments) { UseShellExecute=false,CreateNoWindow=true })) {
                    setup.WaitForExit(); exit=setup.ExitCode;
                }
                if (exit==5) {
                    using (var setup=Process.Start(new ProcessStartInfo(Path.Combine(bundle,"tools/SteamCoopSetup.exe"),arguments) { UseShellExecute=true })) {
                        setup.WaitForExit(); exit=setup.ExitCode;
                    }
                }
                if (exit!=0) throw new IOException(File.Exists(result) ? Json().Deserialize<Reply>(File.ReadAllText(result)).message : "更新安装失败。");
                if (Convert.ToString(SteamCoopInstaller.InstalledState(game)["release_tag"])!=latest.tag_name) throw new IOException("安装后的版本不一致，请重新安装正式包。");
                WriteReply(reply,token,"installed",latest.tag_name);
            }
            return 0;
        } catch (Exception e) {
            WriteReply(reply,token,gameExited ? "failed" : "continue",e.Message);
            if (gameExited && restart) MessageBox.Show("联机更新未完成，已保留原存档。\n"+e.Message,"更新提示");
            return 1;
        } finally {
            bool coherent=false;
            if (gameExited) { try { SteamCoopInstaller.InstalledState(game); coherent=true; } catch {} }
            if (gameExited && restart && coherent) {
                // One-use bypass avoids a failed update/restart loop.
                try {
                    File.WriteAllText(skip,Json().Serialize(new { game=game, lobby=Array.Find(args,a=>a.StartsWith("--lobby=")) ?? "", expires=DateTimeOffset.UtcNow.ToUnixTimeSeconds()+180 }));
                    stage("安装流程结束，正在通过 Steam 重新打开游戏…");
                    Process.Start("steam://rungameid/3611760");
                    var launchWait = Stopwatch.StartNew();
                    while (File.Exists(skip) && launchWait.ElapsedMilliseconds < 20000) Thread.Sleep(100);
                } catch (Exception e) { MessageBox.Show("请从 Steam 再次启动游戏。\n"+e.Message,"联机更新"); }
            }
            if (temp!=null && Directory.Exists(temp)) { try { Directory.Delete(temp,true); } catch {} }
        }
    }
}
