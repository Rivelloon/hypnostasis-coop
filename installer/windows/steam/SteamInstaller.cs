using System;
using System.IO;
using System.Linq;
using System.Collections.Generic;
using System.Diagnostics;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using System.Web.Script.Serialization;
using Microsoft.Win32;

// Steam still launches its original relative EXE path. Godot loads the matching
// external PCK beside the stripped original engine. Native libraries stay intact.
public static class SteamCoopInstaller {
    public const string EngineHash = "2e640e781021d040936a6dc552b084271735d2bf1399a4fd56822a336266e884";
    const string Marker = ".hypnostasis-coop-steam.json";
    const string Backup = "hypnostasis.exe.coop-original";
    const string Pack = "hypnostasis.pck";
    const string EngineStage = ".hypnostasis-coop-engine.new";
    const string PackStage = ".hypnostasis-coop-pack.new";
    const string RestoreStage = ".hypnostasis-coop-restore.new";
    static readonly Encoding Utf8 = new UTF8Encoding(false);
    static JavaScriptSerializer Json() { return new JavaScriptSerializer { MaxJsonLength = 32 * 1024 * 1024 }; }
    static string Hash(string path) { return CoopLocalBuilder.HashFile(path); }
    static void NoLinks(string path) {
        for (string p = Path.GetFullPath(path); !String.IsNullOrEmpty(p); p = Path.GetDirectoryName(p))
            if ((File.Exists(p) || Directory.Exists(p)) && (File.GetAttributes(p) & FileAttributes.ReparsePoint) != 0)
                throw new IOException("不支持链接目录或文件：" + p);
    }
    static string GamePath(string game) {
        game = Path.GetFullPath(game); NoLinks(game);
        if (!String.Equals(Path.GetFileName(game), "hypnostasis.exe", StringComparison.OrdinalIgnoreCase))
            throw new IOException("请选择原游戏 hypnostasis.exe。");
        foreach (string name in new[] { Marker, Backup, Pack, EngineStage, PackStage, RestoreStage })
            NoLinks(Path.Combine(Path.GetDirectoryName(game), name));
        return game;
    }
    static void NotRunning(string game) {
        foreach (var process in Process.GetProcesses()) using (process) {
            string path = null;
            try { path = process.MainModule.FileName; } catch (System.ComponentModel.Win32Exception) {} catch (InvalidOperationException) {}
            if (String.Equals(path, game, StringComparison.OrdinalIgnoreCase))
                throw new IOException("请先退出游戏，再安装或卸载。");
        }
    }
    static string Value(Dictionary<string, object> m, string key) { return m.ContainsKey(key) ? Convert.ToString(m[key]) : ""; }
    static Dictionary<string, object> ReadMarker(string game) {
        var m = Json().Deserialize<Dictionary<string, object>>(File.ReadAllText(Path.Combine(Path.GetDirectoryName(game), Marker), Utf8));
        if (Value(m, "kind") != "HypnostasisCoop.SteamInstall.v1" || !String.Equals(Value(m, "game"), game, StringComparison.OrdinalIgnoreCase) ||
            Value(m, "original_sha256") != CoopLocalBuilder.OriginalHash || Value(m, "engine_sha256") != EngineHash ||
            !Regex.IsMatch(Value(m, "pck_sha256"), "^[0-9a-f]{64}$") || !Regex.IsMatch(Value(m, "bundle_sha256"), "^[0-9a-f]{64}$"))
            throw new IOException("安装记录不匹配；为保护原文件，已停止操作。");
        return m;
    }
    static void MustMatchIfPresent(string path, string hash) {
        if (Directory.Exists(path) || (File.Exists(path) && Hash(path) != hash))
            throw new IOException("文件已被其他程序更改，未覆盖：" + path);
    }
    static void RemoveStage(string path) {
        NoLinks(path);
        if (Directory.Exists(path)) throw new IOException("安装临时文件位置被目录占用：" + path);
        if (File.Exists(path)) File.Delete(path);
    }
    static void Restore(string game, Action<string> log) {
        string dir = Path.GetDirectoryName(game), marker = Path.Combine(dir, Marker), backup = Path.Combine(dir, Backup), pack = Path.Combine(dir, Pack);
        var m = ReadMarker(game);
        string current = File.Exists(game) ? Hash(game) : "";
        if (current != CoopLocalBuilder.OriginalHash && current != EngineHash && current != "")
            throw new IOException("游戏已更新或启动文件被修改。未用旧备份覆盖它；请保留备份并使用对应版本安装包。");
        MustMatchIfPresent(backup, CoopLocalBuilder.OriginalHash);
        MustMatchIfPresent(pack, Value(m, "pck_sha256"));
        if (current != CoopLocalBuilder.OriginalHash && !File.Exists(backup)) throw new IOException("缺少原版备份，无法安全恢复。");
        log("正在恢复原版启动文件；保留全部个人存档……");
        if (current != CoopLocalBuilder.OriginalHash) {
            string restore = Path.Combine(dir, RestoreStage); RemoveStage(restore);
            File.Copy(backup, restore, false);
            if (Hash(restore) != CoopLocalBuilder.OriginalHash) throw new IOException("恢复副本校验失败。");
            if (File.Exists(game)) File.Replace(restore, game, null); else File.Move(restore, game);
        }
        if (Hash(game) != CoopLocalBuilder.OriginalHash) throw new IOException("原版恢复校验失败，备份已保留。");
        if (File.Exists(pack)) File.Delete(pack);
        foreach (string name in new[] { EngineStage, PackStage, RestoreStage }) RemoveStage(Path.Combine(dir, name));
        if (File.Exists(backup)) File.Delete(backup);
        File.Delete(marker);
    }
    static void Exclusive(string game, Action action) {
        // One installer at a time, including separate elevated installer processes.
        using (var gate = new Mutex(false, "Global\\HypnostasisCoopSteamInstaller")) {
            bool held = false;
            try {
                try { held = gate.WaitOne(0); } catch (AbandonedMutexException) { held = true; }
                if (!held) throw new IOException("另一个安装器正在运行，请等待完成。");
                NotRunning(game); action();
            } finally { if (held) gate.ReleaseMutex(); }
        }
    }
    public static void Install(string gameInput, string bundleInput, Action<string> log) {
        string game = GamePath(gameInput), bundle = Path.GetFullPath(bundleInput);
        NoLinks(bundle); string bundleHash = Hash(Path.Combine(bundle, "package.json"));
        Exclusive(game, delegate {
            string dir = Path.GetDirectoryName(game), marker = Path.Combine(dir, Marker), backup = Path.Combine(dir, Backup), pack = Path.Combine(dir, Pack);
            if (File.Exists(marker)) {
                var old = ReadMarker(game);
                if (File.Exists(game) && Hash(game) == EngineHash && File.Exists(pack) && Hash(pack) == Value(old, "pck_sha256") && File.Exists(backup) && Hash(backup) == CoopLocalBuilder.OriginalHash) {
                    if (Value(old, "bundle_sha256") != bundleHash) throw new IOException("已安装另一版 Mod。请先使用“一键卸载恢复单人”，再安装此版。");
                    log("此版本已经安装且文件校验通过。直接从 Steam 启动即可。"); return;
                }
                log("发现未完成的安装或 Steam 修复，先恢复原版……"); Restore(game, log);
            }
            foreach (string name in new[] { Marker, Backup, Pack, EngineStage, PackStage, RestoreStage })
                if (File.Exists(Path.Combine(dir, name)) || Directory.Exists(Path.Combine(dir, name))) throw new IOException("已有同名文件，未覆盖：" + name);
            if (!File.Exists(game) || Hash(game) != CoopLocalBuilder.OriginalHash)
                throw new IOException("仅支持 Steam build 26923420 的原版游戏。当前文件版本不匹配，未修改游戏。");
            if (new DriveInfo(Path.GetPathRoot(game)).AvailableFreeSpace < 6L * 1024 * 1024 * 1024)
                throw new IOException("游戏所在磁盘需要至少 6 GB 临时可用空间。");
            string parent = Path.GetDirectoryName(dir);
            if (String.IsNullOrEmpty(parent)) throw new IOException("请将游戏安装在独立文件夹中。");
            string runtime = Path.Combine(parent, ".hypnostasis-coop-build-" + Guid.NewGuid().ToString("N"));
            bool journal = false;
            try {
                log("校验安装包和原游戏资源，正在生成联机版（通常数分钟）……");
                string result = CoopLocalBuilder.Install(game, bundle, runtime);
                var build = Json().Deserialize<Dictionary<string, object>>(result);
                string engine = Path.Combine(runtime, "HypnostasisCoop.exe"), runtimePack = Path.Combine(runtime, "hypnostasis_coop.pck");
                if (Hash(engine) != EngineHash) throw new IOException("原引擎指纹不匹配。");
                NotRunning(game); NoLinks(game);
                if (Hash(game) != CoopLocalBuilder.OriginalHash) throw new IOException("构建期间游戏发生更新，未安装。");
                var m = new Dictionary<string, object> {
                    { "kind", "HypnostasisCoop.SteamInstall.v1" }, { "game", game }, { "game_build", "26923420" },
                    { "original_sha256", CoopLocalBuilder.OriginalHash }, { "engine_sha256", EngineHash },
                    { "pck_sha256", build["pck_sha256"] }, { "patch_sha256", build["patch_sha256"] }, { "bundle_sha256", bundleHash }
                };
                // This journal owns only fixed, previously absent names. If interrupted,
                // the next install/uninstall restores or recognizes the completed files.
                using (var stream = new FileStream(marker, FileMode.CreateNew, FileAccess.Write, FileShare.None)) {
                    byte[] data = Utf8.GetBytes(Json().Serialize(m)); stream.Write(data, 0, data.Length); stream.Flush(true);
                }
                journal = true;
                log("备份原启动文件并接入 Steam 启动入口……");
                string newEngine = Path.Combine(dir, EngineStage), newPack = Path.Combine(dir, PackStage);
                File.Copy(engine, newEngine, false); File.Copy(runtimePack, newPack, false);
                if (Hash(newEngine) != EngineHash || Hash(newPack) != Value(m, "pck_sha256")) throw new IOException("安装副本校验失败。");
                NotRunning(game);
                if (Hash(game) != CoopLocalBuilder.OriginalHash) throw new IOException("提交期间原游戏发生变化，已停止。");
                File.Move(newPack, pack);
                File.Replace(newEngine, game, backup);
                if (Hash(game) != EngineHash || Hash(backup) != CoopLocalBuilder.OriginalHash) throw new IOException("启动文件校验失败。");
                log("安装成功！以后从 Steam 正常启动即为联机版。请与朋友一起新开档。");
            } catch (Exception error) {
                if (journal) {
                    try { Restore(game, log); } catch (Exception recovery) { throw new IOException(error.Message + "\r\n恢复提示：" + recovery.Message, error); }
                }
                throw;
            } finally {
                if (Directory.Exists(runtime)) {
                    try { CoopLocalBuilder.Uninstall(runtime); }
                    catch (Exception cleanup) { log("临时构建未能自动清理：" + runtime + "\r\n" + cleanup.Message); }
                }
            }
        });
    }
    public static void Uninstall(string gameInput, Action<string> log) {
        string game = GamePath(gameInput);
        Exclusive(game, delegate {
            string dir = Path.GetDirectoryName(game);
            if (!File.Exists(Path.Combine(dir, Marker))) {
                if (File.Exists(game) && Hash(game) == CoopLocalBuilder.OriginalHash && !File.Exists(Path.Combine(dir, Pack)) && !File.Exists(Path.Combine(dir, Backup))) {
                    log("当前已是原版，无需卸载。"); return;
                }
                throw new IOException("没有本安装器的有效记录，未删除任何文件。");
            }
            Restore(game, log); log("卸载成功！Steam 启动已恢复单人版，存档保留。");
        });
    }
    public static string[] DiscoverGames() {
        var roots = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        foreach (RegistryKey hive in new[] { Registry.CurrentUser, Registry.LocalMachine })
            foreach (string key in new[] { @"Software\Valve\Steam", @"Software\WOW6432Node\Valve\Steam" })
                using (var sub = hive.OpenSubKey(key)) if (sub != null)
                    foreach (string name in new[] { "SteamPath", "InstallPath" }) {
                        string p = Convert.ToString(sub.GetValue(name)); if (Directory.Exists(p)) roots.Add(Path.GetFullPath(p));
                    }
        foreach (string root in roots.ToArray()) {
            string vdf = Path.Combine(root, "steamapps", "libraryfolders.vdf");
            if (File.Exists(vdf)) foreach (Match m in Regex.Matches(File.ReadAllText(vdf), "\"path\"\\s*\"([^\"]+)\""))
                roots.Add(m.Groups[1].Value.Replace("\\\\", "\\"));
        }
        var games = new List<string>();
        foreach (string root in roots) {
            string manifest = Path.Combine(root, "steamapps", "appmanifest_3611760.acf");
            string install = "Hypnostasis";
            if (File.Exists(manifest)) {
                Match m = Regex.Match(File.ReadAllText(manifest), "\"installdir\"\\s*\"([^\"]+)\"");
                if (m.Success && m.Groups[1].Value.IndexOfAny(new[] { '/', '\\', ':' }) < 0) install = m.Groups[1].Value;
            }
            foreach (string rel in new[] { @"hypnostasis\hypnostasis.exe", "hypnostasis.exe" }) {
                string p = Path.Combine(root, "steamapps", "common", install, rel);
                if (File.Exists(p)) games.Add(Path.GetFullPath(p));
            }
        }
        return games.Distinct(StringComparer.OrdinalIgnoreCase).OrderBy(x => x).ToArray();
    }
}
