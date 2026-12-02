using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.IO.Compression;
using System.Linq;
using System.Net;
using System.Threading.Tasks;
using System.Web.Script.Serialization;
using System.Windows.Forms;

public static class SteamLauncher {
    public const string VersionText = SteamCoopInstaller.ReleaseVersion;
    const string Repository = "Rivelloon/hypnostasis-coop";
    const string Asset = "Hypnostasis-Coop-Steam-Windows.zip";
    const string MirrorRoot = "https://gitee.com/yu_tragodia/hypnostasis-coop/raw/downloads/";
    static bool preferMirror;

    static T FromSources<T>(Func<bool,T> read) {
        bool first = preferMirror;
        try { return read(first); }
        catch (Exception e) {
            if (!(e is WebException || e is IOException || e is InvalidDataException || e is ArgumentException || e is InvalidOperationException)) throw;
            var result = read(!first);
            preferMirror = !first;
            return result;
        }
    }
    public static Release[] Catalog() {
        return FromSources(delegate(bool mirror) {
            using (var client = Connect()) {
                var url = mirror ? MirrorRoot + "releases.json" : "https://api.github.com/repos/" + Repository + "/releases?per_page=100";
                var rows = new JavaScriptSerializer().Deserialize<Release[]>(client.DownloadString(url));
                if (rows == null || rows.Length == 0) throw new InvalidDataException("更新列表为空。");
                return rows;
            }
        });
    }
    static string AssetUrl(AssetInfo asset, bool mirror) {
        string prefix = "https://github.com/" + Repository + "/releases/download/";
        if (asset.browser_download_url == null || !asset.browser_download_url.StartsWith(prefix, StringComparison.Ordinal))
            throw new InvalidDataException("未知的发布地址。");
        string path = asset.browser_download_url.Substring(prefix.Length);
        var parts = path.Split('/');
        if (parts.Length != 2 || parts[1] != asset.name || (asset.name != Asset && asset.name != "compatibility.json"))
            throw new InvalidDataException("无效的附件地址。");
        ParseTag(parts[0]);
        return mirror ? MirrorRoot + path : asset.browser_download_url;
    }
    public static byte[] VerifiedBytes(AssetInfo asset, long limit, Action<int> progress = null) {
        if (asset.size < 1 || asset.size > limit) throw new InvalidDataException("附件大小无效。");
        return FromSources(delegate(bool mirror) {
            using (var client = Connect())
            using (var input = client.OpenRead(AssetUrl(asset, mirror)))
            using (var hash = System.Security.Cryptography.SHA256.Create()) {
                var data = new byte[(int)asset.size];
                int previous = -1;
                for (int offset = 0; offset < data.Length;) {
                    int count = input.Read(data, offset, Math.Min(65536, data.Length - offset));
                    if (count == 0) throw new EndOfStreamException();
                    offset += count;
                    int percent = (int)(100L * offset / data.Length);
                    if (progress != null && previous != percent) { progress(percent); previous = percent; }
                }
                if (input.ReadByte() != -1 || "sha256:" + BitConverter.ToString(hash.ComputeHash(data)).Replace("-", "").ToLowerInvariant() != asset.digest)
                    throw new InvalidDataException("更新附件校验失败。");
                return data;
            }
        });
    }
    static readonly string LocalBundle = Path.GetFullPath(Path.Combine(AppDomain.CurrentDomain.BaseDirectory, ".."));
    public class AssetInfo { public string name, digest, browser_download_url; public long size; }
    public class Release { public string tag_name; public bool draft, prerelease; public AssetInfo[] assets; }
    public static Version ParseTag(string tag) {
        Version version;
        if (tag == null || !tag.StartsWith("coop-v", StringComparison.Ordinal) ||
            !Version.TryParse(tag.Substring(6), out version) || version.Build < 0 ||
            version.Revision >= 0 || tag != "coop-v" + version.ToString()) throw new InvalidDataException("发布版本号无效。");
        return version;
    }
    public static AssetInfo SelectAsset(Release release) {
        ParseTag(release.tag_name);
        if (release.draft || release.prerelease) throw new InvalidDataException("需要正式发布版。");
        var asset = (release.assets ?? new AssetInfo[0]).Single(a => a.name == Asset);
        string url = "https://github.com/" + Repository + "/releases/download/" + release.tag_name + "/" + Asset;
        if (asset.browser_download_url != url || asset.size <= 0 || asset.size > 64 * 1024 * 1024 ||
            !System.Text.RegularExpressions.Regex.IsMatch(asset.digest ?? "", @"^sha256:[0-9a-f]{64}\z"))
            throw new InvalidDataException("GitHub 安装包缺少有效下载地址、大小或 SHA-256。");
        return asset;
    }
    public sealed class Client : WebClient {
        protected override WebRequest GetWebRequest(Uri address) {
            var request = base.GetWebRequest(address);
            request.Timeout = 15000;
            if (request is HttpWebRequest) ((HttpWebRequest)request).ReadWriteTimeout = 30000;
            return request;
        }
    }
    public static Client Connect() {
        ServicePointManager.SecurityProtocol |= SecurityProtocolType.Tls12;
        var client = new Client();
        client.Encoding = System.Text.Encoding.UTF8;
        client.Headers[HttpRequestHeader.UserAgent] = "Hypnostasis-Coop-Launcher/" + VersionText;
        return client;
    }
    public static Release Latest() {
        return Catalog().Where(r => !r.draft && !r.prerelease && (r.tag_name ?? "").StartsWith("coop-v"))
            .OrderByDescending(r => ParseTag(r.tag_name)).First();
    }
    public static void VerifyArchive(string archive, AssetInfo asset) {
        if (new FileInfo(archive).Length != asset.size || "sha256:" + CoopLocalBuilder.HashFile(archive) != asset.digest)
            throw new InvalidDataException("下载不完整或校验失败，请重试。");
    }
    static Version Installed() {
        string active=Path.Combine(SteamBridgeWorker.Home,"active.json");
        if(File.Exists(active) && File.Exists(Path.Combine(SteamBridgeWorker.Home,"launch.json"))) return ParseTag(SteamBridgeWorker.Read<SteamBridgeWorker.Active>(active).release_tag);
        var games = SteamCoopInstaller.DiscoverGames();
        if (games.Length != 1) return null;
        string dir = Path.GetDirectoryName(games[0]), marker = Path.Combine(dir, ".hypnostasis-coop-steam.json");
        if (!File.Exists(marker) || !File.Exists(Path.Combine(dir, "hypnostasis.pck"))) return null;
        var m = new JavaScriptSerializer().Deserialize<Dictionary<string,object>>(File.ReadAllText(marker));
        if (!m.ContainsKey("release_tag") || !String.Equals(Convert.ToString(m["game"]), games[0], StringComparison.OrdinalIgnoreCase)
            || CoopLocalBuilder.HashFile(games[0]) != Convert.ToString(m["engine_sha256"])) return null;
        // A prepared update journal can still have the previous pack on disk.
        if (m.ContainsKey("previous_pck_sha256") &&
            CoopLocalBuilder.HashFile(Path.Combine(dir, "hypnostasis.pck")) != Convert.ToString(m["pck_sha256"])) return null;
        return ParseTag(Convert.ToString(m["release_tag"]));
    }
    static bool Ask(string message) { return MessageBox.Show(message, "Hypnostasis 联机", MessageBoxButtons.OKCancel) == DialogResult.OK; }
    static void Play() { Process.Start("steam://rungameid/3611760"); }
    static void Run(bool play, IProgress<string> status) {
        if(!play) {
            using(var setup=Process.Start(new ProcessStartInfo(Path.Combine(LocalBundle,"tools/SteamCoopSetup.exe"),"--install --from-launcher"){UseShellExecute=true})){setup.WaitForExit();Environment.ExitCode=setup.ExitCode;}return;
        }
        var local = new Version(VersionText);
        var installed = Installed();
        Release latest = null;
        try { latest = Latest(); ParseTag(latest.tag_name); }
        catch (Exception) {
            latest = null;
            string action = play && installed != null ? "启动已安装的联机版" : "使用本地安装包";
            if (!Ask("暂时无法检查 GitHub 更新，请检查网络或稍后重试。\n是否" + action + "？")) return;
        }
        Version target = latest != null && ParseTag(latest.tag_name) > local ? ParseTag(latest.tag_name) : local;
        if (play && installed != null && installed >= target) {
            if (play) Play(); else MessageBox.Show("当前已安装联机版 " + installed + "。", "已是最新可用版本");
            return;
        }
        string bundle = LocalBundle, temp = null;
        try {
            if (target > local) {
                var asset = SelectAsset(latest);
                if (!Ask("有新版联机包 " + target + "。关闭游戏后点确定，即可下载并直接更新。")) return;
                temp = Path.Combine(Path.GetTempPath(), "Hypnostasis-Coop-" + Guid.NewGuid().ToString("N"));
                Directory.CreateDirectory(temp);
                string zip = Path.Combine(temp, Asset);
                status.Report("正在下载并校验联机版 " + target + "…");
                File.WriteAllBytes(zip, VerifiedBytes(asset, 64 * 1024 * 1024));
                VerifyArchive(zip, asset);
                bundle = Path.Combine(temp, "bundle");
                ZipFile.ExtractToDirectory(zip, bundle);
            }
            status.Report("正在打开安装器，请按窗口提示完成更新。");
            using (var setup = Process.Start(new ProcessStartInfo(Path.Combine(bundle, "tools", "SteamCoopSetup.exe"), "--install --from-launcher") { UseShellExecute = true })) {
                setup.WaitForExit();
                if (setup.ExitCode == 0 && play) Play();
            }
        } finally { if (temp != null && Directory.Exists(temp)) Directory.Delete(temp, true); }
    }
    [STAThread] public static void Main(string[] args) {
        if(args.Length==2 && args[0]=="--bridge-uninstall") {
            using(var p=Process.Start(new ProcessStartInfo(Path.Combine(AppDomain.CurrentDomain.BaseDirectory,"SteamCoopSetup.exe"),"--uninstall"){UseShellExecute=true})){p.WaitForExit();Environment.ExitCode=p.ExitCode;}return;
        }
        if (args.Length>=3 && args[0]=="--bridge-run") {Environment.ExitCode=SteamBridgeWorker.Run(args);return;}
        if (args.Length==4 && args[0]=="--bridge-prepare") {
            try {var active=SteamBridgeWorker.Prepare(args[1],args[2],LocalBundle,delegate(string s){});SteamBridgeWorker.Atomic(args[3],active);Environment.ExitCode=0;}
            catch(Exception e){File.WriteAllText(args[3],e.Message);Environment.ExitCode=1;}return;
        }

        if (Array.IndexOf(args,"--apply-update")>=0) { Environment.ExitCode=SteamAutoUpdate.Apply(args,false); return; }
        if (Array.IndexOf(args,"--game-start")>=0) { Environment.ExitCode=SteamAutoUpdate.Run(args); return; }
        Application.EnableVisualStyles();
        using (var form = new Form { Text = "Hypnostasis 联机启动器", Width = 440, Height = 115,
                ControlBox = false, StartPosition = FormStartPosition.CenterScreen, FormBorderStyle = FormBorderStyle.FixedDialog }) {
            var label = new Label { Text = "正在检查已安装版本和 GitHub 更新…", AutoSize = true, Left = 18, Top = 20 };
            form.Controls.Add(label);
            form.Shown += async delegate {
                var status = new Progress<string>(message => label.Text = message);
                try { await Task.Run(delegate { Run(args.Contains("--play"), status); }); }
                catch (Exception e) { MessageBox.Show(form, e.Message, "联机更新未完成"); }
                finally { form.Close(); }
            };
            Application.Run(form);
        }
    }
}
