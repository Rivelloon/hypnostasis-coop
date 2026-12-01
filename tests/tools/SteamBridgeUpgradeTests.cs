using System;
using System.IO;
using System.Linq;
using System.Collections.Generic;
using System.Web.Script.Serialization;

// Compile against the PREVIOUS published SteamLauncher.exe, in a fresh process.
// root must contain its genuine active.json, worker.json, bundle and runtime.
public static class SteamBridgeUpgradeTests {
    static readonly List<string> checks = new List<string>();
    static void Check(bool ok, string name) { if (!ok) throw new Exception("FAIL: " + name); checks.Add(name); Console.WriteLine("PASS: " + name); }
    public static string Run(string root, string game, string zip, string installedState, string previousTag) {
        root = Path.GetFullPath(root);
        if (!root.StartsWith(Path.GetFullPath(".local") + "\\", StringComparison.OrdinalIgnoreCase)) throw new IOException("Isolated .local fixture required");
        var old = SteamBridgeWorker.Read<SteamBridgeWorker.Active>(Path.Combine(root, "active.json"));
        var good = SteamBridgeWorker.Read<SteamBridgeWorker.Active>(installedState);
        Check(old.release_tag == previousTag && SteamLauncher.ParseTag(good.release_tag) > SteamLauncher.ParseTag(old.release_tag), "genuine previous active state precedes target release");
        Check(SteamBridgeWorker.Hash(System.Reflection.Assembly.GetAssembly(typeof(SteamBridgeWorker)).Location) == old.worker_sha256, "test executes the published previous worker bytes");
        Check(SteamBridgeWorker.Hash(SteamBridgeWorker.Child(root, old.pack)) == old.pack_sha256, "previous runtime fingerprint verified");
        string before = SteamBridgeWorker.Hash(Path.Combine(root, "active.json")), original = SteamBridgeWorker.Hash(game);
        var asset = new SteamLauncher.AssetInfo { name = "Hypnostasis-Coop-Steam-Windows.zip", size = new FileInfo(zip).Length, digest = "sha256:" + SteamBridgeWorker.Hash(zip), browser_download_url = "https://github.com/Rivelloon/hypnostasis-coop/releases/download/" + good.release_tag + "/Hypnostasis-Coop-Steam-Windows.zip" };
        var release = new SteamLauncher.Release { tag_name = good.release_tag, assets = new[] { asset } };
        var metadata = new SteamBridgeWorker.Compatibility { release_tag = good.release_tag, game_build = good.game_build, original_sha256 = good.original_sha256, bridge_protocol = 1 };
        Action<string> log = Console.WriteLine;
        Action<SteamLauncher.AssetInfo, string> download = (a, p) => File.Copy(zip, p);
        var fallback = SteamBridgeWorker.UpdateCore(root, game, log, () => { throw new IOException("offline fixture"); }, r => metadata, download);
        Check(fallback.release_tag == previousTag && SteamBridgeWorker.Hash(Path.Combine(root, "active.json")) == before, "offline preserves compatible previous installation");
        fallback = SteamBridgeWorker.UpdateCore(root, game, log, () => new SteamLauncher.Release[0], r => metadata, download);
        Check(fallback.release_tag == previousTag, "no compatible update retains previous version");
        fallback = SteamBridgeWorker.UpdateCore(root, game, log, () => new[] { release }, r => new SteamBridgeWorker.Compatibility { release_tag = good.release_tag, game_build = "999", original_sha256 = new string('0', 64), bridge_protocol = 1 }, download);
        Check(fallback.release_tag == previousTag, "release for another original game is skipped");
        asset.digest = "sha256:" + new string('0', 64);
        fallback = SteamBridgeWorker.UpdateCore(root, game, log, () => new[] { release }, r => metadata, download);
        Check(fallback.release_tag == previousTag && SteamBridgeWorker.Hash(Path.Combine(root, "active.json")) == before, "corrupt download cannot replace previous installation");
        asset.digest = "sha256:" + SteamBridgeWorker.Hash(zip);
        var now = SteamBridgeWorker.UpdateCore(root, game, log, () => new[] { release }, r => metadata, download);
        Check(now.release_tag == good.release_tag, "old published worker upgrades through downloaded new worker");
        Check(now.pack_sha256 == good.pack_sha256 && SteamBridgeWorker.Hash(SteamBridgeWorker.Child(root, now.pack)) == good.pack_sha256, "auto-upgrade builds same product as direct installation");
        Check(SteamBridgeWorker.Read<SteamBridgeWorker.Active>(Path.Combine(root, "previous.json")).release_tag == previousTag, "previous generation retained for recovery");
        var pointer = SteamBridgeWorker.Read<SteamBridge.Pointer>(Path.Combine(root, "worker.json"));
        Check(pointer.worker == now.bundle + "/tools/SteamLauncher.exe" && pointer.worker_sha256 == now.worker_sha256, "fixed entry points to new verified worker");
        fallback = SteamBridgeWorker.UpdateCore(root, game, log, () => new[] { new SteamLauncher.Release { tag_name = previousTag } }, r => metadata, download);
        Check(fallback.release_tag == good.release_tag, "older release catalog cannot downgrade current version");
        fallback = SteamBridgeWorker.UpdateCore(root, game, log, () => { throw new IOException("offline fixture"); }, r => metadata, download);
        Check(fallback.release_tag == good.release_tag, "updated compatible installation remains usable offline");
        Check(!Directory.GetDirectories(root, "download-*").Any(), "temporary downloads cleaned after success and failure");
        Check(SteamBridgeWorker.Hash(game) == original, "original game untouched by updater");
        return new JavaScriptSerializer().Serialize(new { pass = true, checks = checks, actual_steam_ui = false, transport = "injected catalog with exact release ZIP; genuine previous worker and real downloaded new helper", active = now });
    }
}
