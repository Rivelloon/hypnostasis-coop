// Local assembly only. Requires Windows .NET Framework; no third-party libraries.
using System;
using System.IO;
using System.Text;
using System.Linq;
using System.Collections.Generic;
using System.Security.Cryptography;
using System.Web.Script.Serialization;
using System.Diagnostics;
using System.Threading.Tasks;

public static class CoopLocalBuilder {
    public const string OriginalHash = "d1549a15940eec6fb8ea9680334ad0751dc0d190a1bd5635a413fb520a523c14";
    public const string IndexHash = "948e887b61b22d558e4c15bbcaa26f64ca3b26b4a28f74513c09bec57efda4a6";
    const string MarkerName = ".hypnostasis-coop-install.json";
    const string MarkerKind = "HypnostasisCoop.LocalRuntime.v1";
    static readonly UTF8Encoding Utf8 = new UTF8Encoding(false, true);
    class Entry { public string Name, Md5; public long Offset, Size, NewOffset; public byte[] Data; }
    static JavaScriptSerializer Json() { return new JavaScriptSerializer { MaxJsonLength = 32 * 1024 * 1024 }; }
    static string Hex(byte[] x) { return BitConverter.ToString(x).Replace("-", "").ToLowerInvariant(); }
    static string Hash(byte[] x) { using (var h = SHA256.Create()) return Hex(h.ComputeHash(x)); }
    public static string HashFile(string path) { using (var s = File.OpenRead(path)) using (var h = SHA256.Create()) return Hex(h.ComputeHash(s)); }
    static string Full(string path) { return Path.GetFullPath(path).TrimEnd(Path.DirectorySeparatorChar); }
    static bool Under(string p, string root) { return p.Equals(root, StringComparison.OrdinalIgnoreCase) || p.StartsWith(root + Path.DirectorySeparatorChar, StringComparison.OrdinalIgnoreCase); }
    static void OutsideOriginalSaves(string path) {
        string roaming = Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData);
        foreach (string root in new[] { Path.Combine(roaming, "Godot", "app_userdata", "Hypnostasis"), Path.Combine(roaming, "Hypnostasis") })
            if (Under(path, Full(root)) || Under(Full(root), path)) throw new InvalidOperationException("Path overlaps original save location");
    }
    static void NoLinks(string path) {
        string p = Path.GetFullPath(path);
        while (!String.IsNullOrEmpty(p)) {
            if ((File.Exists(p) || Directory.Exists(p)) && (File.GetAttributes(p) & FileAttributes.ReparsePoint) != 0)
                throw new InvalidDataException("Reparse point is not allowed: " + p);
            string next = Path.GetDirectoryName(p); if (next == p) break; p = next;
        }
    }
    static string SafeName(string name) {
        if (String.IsNullOrEmpty(name) || name.IndexOfAny(new[] {'\\', ':', '\0'}) >= 0 || name.StartsWith("/") || name.EndsWith("/") ||
            name.Split('/').Any(x => x == "" || x == "." || x == ".." || x.IndexOfAny(Path.GetInvalidFileNameChars()) >= 0))
            throw new InvalidDataException("Unsafe resource/file path: " + name);
        return name;
    }
    static string Child(string root, string name) { SafeName(name); string p = Full(Path.Combine(root, name.Replace('/', Path.DirectorySeparatorChar))); if (!Under(p, Full(root))) throw new InvalidDataException("Path escaped root"); NoLinks(p); return p; }
    static string Quote(string s) {
        var b = new StringBuilder("\"");
        foreach (char c in s) {
            switch (c) {
                case '"': b.Append("\\\""); break; case '\\': b.Append("\\\\"); break;
                case '\b': b.Append("\\b"); break; case '\f': b.Append("\\f"); break; case '\n': b.Append("\\n"); break;
                case '\r': b.Append("\\r"); break; case '\t': b.Append("\\t"); break;
                default: if (c < 32) b.Append("\\u" + ((int)c).ToString("x4")); else b.Append(c); break;
            }
        }
        return b.Append('"').ToString();
    }
    static long Align(long n, long unit) { return checked((n + unit - 1) / unit * unit); }
    static Dictionary<string, byte[]> ReadTree(string root) {
        NoLinks(root);
        if (!Directory.Exists(root)) throw new DirectoryNotFoundException(root);
        var result = new Dictionary<string, byte[]>(StringComparer.Ordinal);
        var todo = new Stack<string>(); todo.Push(root);
        while (todo.Count > 0) {
            var dir = todo.Pop(); NoLinks(dir);
            foreach (var sub in Directory.GetDirectories(dir)) { NoLinks(sub); todo.Push(sub); }
            foreach (var file in Directory.GetFiles(dir)) {
                NoLinks(file); string name = SafeName(file.Substring(root.Length + 1).Replace('\\', '/'));
                result.Add(name, File.ReadAllBytes(file));
            }
        }
        return result;
    }
    static string Fingerprint(Dictionary<string, byte[]> data) {
        string rows = "[" + String.Join(",", data.OrderBy(p => p.Key, StringComparer.Ordinal).Select(p => "[" + Quote(p.Key) + "," + Quote(Hash(p.Value)) + "]")) + "]";
        return Hash(Utf8.GetBytes(rows));
    }
    static Dictionary<string, object> ParseObject(string path) { return Json().Deserialize<Dictionary<string, object>>(File.ReadAllText(path, Utf8)); }
    static string Manifest(string original, string engine, string patch, string native) {
        // Same sorted compact JSON as build_local.py. All values here are ASCII.
        return "{\"engine_sha256\":" + Quote(engine) + ",\"game_build\":\"27001800\",\"native_sha256\":" + Quote(native) + ",\"original_sha256\":" + Quote(original) + ",\"patch_sha256\":" + Quote(patch) + ",\"schema\":1}";
    }
    static void CopyRange(Stream source, Stream target, long count, HashAlgorithm hash) {
        byte[] buffer = new byte[(int)Math.Min(4 * 1024 * 1024, Math.Max(1, count))]; long left = count;
        while (left > 0) {
            int n = source.Read(buffer, 0, (int)Math.Min(left, buffer.Length));
            if (n == 0) throw new EndOfStreamException("Truncated original game");
            if (target != null) target.Write(buffer, 0, n);
            if (hash != null) hash.TransformBlock(buffer, 0, n, buffer, 0);
            left -= n;
        }
        if (hash != null) hash.TransformFinalBlock(new byte[0], 0, 0);
    }
    static void VerifyBundle(string bundle, Dictionary<string, byte[]> patch) {
        var package = ParseObject(Child(bundle, "package.json"));
        if (Convert.ToString(package["kind"]) != "HypnostasisCoop.SourceBundle.v1") throw new InvalidDataException("Unknown source bundle");
        var files = (Dictionary<string, object>)package["files"];
        foreach (var p in files) if (HashFile(Child(bundle, p.Key)) != Convert.ToString(p.Value)) throw new InvalidDataException("Bundle hash mismatch: " + p.Key);
        foreach (var p in patch) {
            string name = "patch/" + p.Key;
            if (!files.ContainsKey(name) || Convert.ToString(files[name]) != Hash(p.Value)) throw new InvalidDataException("Unlisted/changed patch: " + p.Key);
        }
        if (files.Keys.Count(x => x.StartsWith("patch/", StringComparison.Ordinal)) != patch.Count) throw new InvalidDataException("Missing patch source");
    }
    public static string Install(string gameInput, string bundleInput, string targetInput) {
        string game = Full(gameInput), bundle = Full(bundleInput), target = Full(targetInput), sourceDir = Path.GetDirectoryName(game);
        NoLinks(game); NoLinks(bundle); NoLinks(target); OutsideOriginalSaves(target);
        if (!File.Exists(game)) throw new FileNotFoundException("Select the original installed hypnostasis.exe", game);
        if (Under(target, sourceDir) || Under(sourceDir, target)) throw new InvalidOperationException("Target overlaps the original game installation");
        if (Under(target, bundle) || Under(bundle, target)) throw new InvalidOperationException("Target overlaps source bundle");
        if (Directory.Exists(target) || File.Exists(target)) throw new IOException("Target already exists; no overwrite/update is performed");
        string parent = Path.GetDirectoryName(target);
        if (!Directory.Exists(parent)) throw new DirectoryNotFoundException("Target parent must already exist: " + parent);
        string index = Child(bundle, "index.json");
        if (HashFile(index) != IndexHash) throw new InvalidDataException("Audited resource index hash mismatch");
        var patch = ReadTree(Child(bundle, "patch")); VerifyBundle(bundle, patch);
        if (patch.ContainsKey("coop_build_manifest.json")) throw new InvalidDataException("Build manifest must be generated");
        var native = new Dictionary<string, byte[]>(StringComparer.Ordinal);
        foreach (var f in Directory.GetFiles(sourceDir)) {
            string n = Path.GetFileName(f);
            if (Path.GetExtension(n).Equals(".dll", StringComparison.OrdinalIgnoreCase) || n == "steam_appid.txt") { NoLinks(f); native.Add(SafeName(n), File.ReadAllBytes(f)); }
        }
        var rows = Json().Deserialize<List<Dictionary<string, object>>>(File.ReadAllText(index, Utf8));
        if (rows.Count != 19214) throw new InvalidDataException("Unexpected audited resource count");
        string stage = target + ".building-" + Guid.NewGuid().ToString("N");
        var created = new List<string>(); bool moved = false;
        using (var source = new FileStream(game, FileMode.Open, FileAccess.Read, FileShare.Read)) {
            string gameHash; using (var sha = SHA256.Create()) gameHash = Hex(sha.ComputeHash(source));
            if (gameHash != OriginalHash) throw new InvalidDataException("Game build differs from audited build 27001800; refusing to install");
            source.Position = source.Length - 12;
            var reader = new BinaryReader(source, Utf8, true);
            ulong packSize = reader.ReadUInt64(); uint magic = reader.ReadUInt32();
            if (magic != 0x43504447 || packSize >= (ulong)(source.Length - 12)) throw new InvalidDataException("Invalid embedded pack trailer");
            long engineSize = source.Length - (long)packSize - 12;
            source.Position = 0; string engineHash;
            using (var sha = SHA256.Create()) { CopyRange(source, null, engineSize, sha); engineHash = Hex(sha.Hash); }
            var entries = new Dictionary<string, Entry>(StringComparer.Ordinal);
            foreach (var r in rows) {
                string name = Convert.ToString(r["path"]); if (name.StartsWith("res://", StringComparison.Ordinal)) name = name.Substring(6); SafeName(name);
                long pos = Convert.ToInt64(r["offset"]), size = Convert.ToInt64(r["size"]);
                string md5 = Convert.ToString(r["md5"]);
                if (Convert.ToInt32(r["flags"]) != 0 || pos < engineSize || size < 0 || pos > source.Length - 12 - size || md5.Length != 32)
                    throw new InvalidDataException("Invalid/encrypted original resource: " + name);
                entries.Add(name, new Entry { Name = name, Offset = pos, Size = size, Md5 = md5 });
            }
            string manifest = Manifest(gameHash, engineHash, Fingerprint(patch), Fingerprint(native));
            patch.Add("coop_build_manifest.json", Utf8.GetBytes(manifest));
            foreach (string path in patch.Keys) {
                if (path.EndsWith(".gd", StringComparison.Ordinal)) { entries.Remove(path + ".remap"); entries.Remove(path.Substring(0, path.Length - 3) + ".gdc"); }
            }
            if (patch.ContainsKey("project.godot")) entries.Remove("project.binary");
            foreach (var p in patch) {
                string md5; using (var h = MD5.Create()) md5 = Hex(h.ComputeHash(p.Value));
                entries[p.Key] = new Entry { Name = p.Key, Data = p.Value, Size = p.Value.Length, Md5 = md5 };
            }
            var ordered = entries.Values.OrderBy(x => x.Name, StringComparer.Ordinal).ToList();
            long table = ordered.Sum(x => 4 + Align(Utf8.GetByteCount(x.Name), 4) + 8 + 8 + 16 + 4);
            long filebase = Align(100 + table, 16), offset = 0;
            foreach (var e in ordered) { e.NewOffset = offset; offset = Align(offset + e.Size, 16); }
            try {
                Directory.CreateDirectory(stage);
                string pck = Path.Combine(stage, "hypnostasis_coop.pck"); created.Add(pck);
                using (var output = new FileStream(pck, FileMode.CreateNew, FileAccess.Write, FileShare.None)) {
                    var w = new BinaryWriter(output, Utf8, true);
                    foreach (uint n in new uint[] { 0x43504447, 2, 4, 5, 0, 0 }) w.Write(n);
                    w.Write((ulong)filebase); for (int i = 0; i < 16; i++) w.Write((uint)0); w.Write((uint)ordered.Count);
                    foreach (var e in ordered) {
                        byte[] n = Utf8.GetBytes(e.Name); int plen = (int)Align(n.Length, 4);
                        w.Write((uint)plen); w.Write(n); w.Write(new byte[plen - n.Length]); w.Write((ulong)e.NewOffset); w.Write((ulong)e.Size);
                        for (int i = 0; i < 32; i += 2) w.Write(Convert.ToByte(e.Md5.Substring(i, 2), 16)); w.Write((uint)0);
                    }
                    w.Write(new byte[(int)(filebase - output.Position)]);
                    foreach (var e in ordered) {
                        output.Position = filebase + e.NewOffset;
                        if (e.Data != null) output.Write(e.Data, 0, e.Data.Length);
                        else {
                            source.Position = e.Offset;
                            using (var h = MD5.Create()) { CopyRange(source, output, e.Size, h); if (Hex(h.Hash) != e.Md5) throw new InvalidDataException("Original resource MD5 mismatch: " + e.Name); }
                        }
                    }
                }
                string exe = Path.Combine(stage, "HypnostasisCoop.exe"); created.Add(exe);
                using (var output = new FileStream(exe, FileMode.CreateNew, FileAccess.Write, FileShare.None)) { source.Position = 0; CopyRange(source, output, engineSize, null); }
                foreach (var p in native) { string path = Path.Combine(stage, p.Key); created.Add(path); File.WriteAllBytes(path, p.Value); }
                var build = Json().Deserialize<Dictionary<string, object>>(manifest);
                build.Add("engine_bytes", engineSize); build.Add("resources", ordered.Count); build.Add("overrides", patch.Keys.OrderBy(x => x, StringComparer.Ordinal).ToArray());
                string buildPath = Path.Combine(stage, "build.json"); created.Add(buildPath); File.WriteAllText(buildPath, Json().Serialize(build), Utf8);
                var inventory = new SortedDictionary<string, string>(StringComparer.Ordinal);
                foreach (string p in created) inventory.Add(Path.GetFileName(p), HashFile(p));
                var marker = new Dictionary<string, object> { { "kind", MarkerKind }, { "schema", 1 }, { "target", target }, { "source_game", game }, { "original_sha256", gameHash }, { "files", inventory } };
                string markerPath = Path.Combine(stage, MarkerName); created.Add(markerPath); File.WriteAllText(markerPath, Json().Serialize(marker), Utf8);
                // Never merge into or replace an existing directory, including a race-created one.
                NoLinks(parent); if (Directory.Exists(target) || File.Exists(target)) throw new IOException("Target appeared during build");
                Directory.Move(stage, target); moved = true;
                return Json().Serialize(new { runtime = target, resources = ordered.Count, overrides = patch.Count, patch_sha256 = build["patch_sha256"], pck_sha256 = inventory["hypnostasis_coop.pck"] });
            } finally {
                if (!moved && Directory.Exists(stage)) {
                    // Only this call's known files; no recursive deletion and no source/profile paths.
                    foreach (var p in created) { NoLinks(p); if (File.Exists(p)) File.Delete(p); }
                    if (!Directory.EnumerateFileSystemEntries(stage).Any()) Directory.Delete(stage, false);
                }
            }
        }
    }
    static Dictionary<string, object> RuntimeMarker(string target) {
        NoLinks(target); OutsideOriginalSaves(target); var marker = ParseObject(Child(target, MarkerName));
        if (Convert.ToString(marker["kind"]) != MarkerKind || !Full(Convert.ToString(marker["target"])).Equals(target, StringComparison.OrdinalIgnoreCase) || Convert.ToString(marker["original_sha256"]) != OriginalHash)
            throw new InvalidDataException("Not the marked runtime installation");
        string original = Path.GetDirectoryName(Full(Convert.ToString(marker["source_game"])));
        if (Under(target, original) || Under(original, target)) throw new InvalidDataException("Runtime overlaps original installation");
        return marker;
    }
    public static void Uninstall(string targetInput) {
        string target = Full(targetInput); var marker = RuntimeMarker(target);
        var files = (Dictionary<string, object>)marker["files"];
        // Flat owned runtime only. Refuse profiles, directories, extras, modifications and reparse points.
        if (Directory.GetDirectories(target).Length != 0) throw new IOException("Unexpected directory; refusing to remove runtime or saves");
        var actual = Directory.GetFiles(target).Select(Path.GetFileName).Where(x => x != MarkerName).OrderBy(x => x, StringComparer.Ordinal).ToArray();
        if (!actual.SequenceEqual(files.Keys.OrderBy(x => x, StringComparer.Ordinal))) throw new IOException("Runtime file inventory changed; refusing removal");
        foreach (var p in files) if (HashFile(Child(target, p.Key)) != Convert.ToString(p.Value)) throw new IOException("Runtime file changed; refusing removal: " + p.Key);
        foreach (var p in files) File.Delete(Child(target, p.Key));
        File.Delete(Child(target, MarkerName)); Directory.Delete(target, false);
    }
    static string WinArg(string s) {
        // CommandLineToArgvW/C runtime quoting, including trailing backslashes.
        var b = new StringBuilder("\""); int slashes = 0;
        foreach (char c in s) {
            if (c == '\\') { slashes++; continue; }
            if (c == '"') { b.Append('\\', slashes * 2 + 1); b.Append(c); }
            else { b.Append('\\', slashes); b.Append(c); } slashes = 0;
        }
        b.Append('\\', slashes * 2); return b.Append('"').ToString();
    }
    public static int Launch(string targetInput, string profileRootInput, string profile, bool headless, string[] extra) {
        string target = Full(targetInput); var marker = RuntimeMarker(target);
        if (String.IsNullOrEmpty(profile) || profile.Any(c => !(c >= 'a' && c <= 'z') && !(c >= 'A' && c <= 'Z') && !(c >= '0' && c <= '9') && c != '_' && c != '-')) throw new ArgumentException("Use a simple profile name");
        string profileRoot = Full(profileRootInput), sourceDir = Path.GetDirectoryName(Full(Convert.ToString(marker["source_game"])));
        if (Under(profileRoot, target) || Under(target, profileRoot) || Under(profileRoot, sourceDir) || Under(sourceDir, profileRoot)) throw new InvalidOperationException("Profiles must be separate from runtime/original installation");
        NoLinks(profileRoot); OutsideOriginalSaves(profileRoot); string profileDir = Child(profileRoot, profile); NoLinks(profileDir);
        foreach (string n in new[] { "Roaming", "Local", "logs" }) Directory.CreateDirectory(Child(profileDir, n));
        var files = (Dictionary<string, object>)marker["files"];
        foreach (var p in files) if (HashFile(Child(target, p.Key)) != Convert.ToString(p.Value)) throw new InvalidDataException("Runtime file hash mismatch: " + p.Key);
        var argv = new List<string> { "--main-pack", Child(target, "hypnostasis_coop.pck"), "--log-file", Child(profileDir, "logs/godot.log") };
        if (headless) argv.Add("--headless"); if (extra != null) argv.AddRange(extra);
        var si = new ProcessStartInfo { FileName = Child(target, "HypnostasisCoop.exe"), Arguments = String.Join(" ", argv.Select(WinArg)), WorkingDirectory = target, UseShellExecute = false, CreateNoWindow = true, RedirectStandardOutput = true, RedirectStandardError = true };
        si.EnvironmentVariables["APPDATA"] = Child(profileDir, "Roaming"); si.EnvironmentVariables["LOCALAPPDATA"] = Child(profileDir, "Local");
        // No Steam bypass flags or global environment/Steam launch-option changes.
        using (var log = new StreamWriter(Child(profileDir, "logs/process.log"), false, Utf8)) using (var p = new Process { StartInfo = si }) {
            object gate = new object(); p.OutputDataReceived += (s, e) => { if (e.Data != null) lock (gate) { log.WriteLine(e.Data); log.Flush(); } };
            p.ErrorDataReceived += (s, e) => { if (e.Data != null) lock (gate) { log.WriteLine(e.Data); log.Flush(); } };
            p.Start(); File.WriteAllText(Child(profileDir, "pid.txt"), p.Id.ToString(), Utf8); Console.WriteLine("PID " + p.Id + "; profile " + profileDir);
            p.BeginOutputReadLine(); p.BeginErrorReadLine(); p.WaitForExit(); return p.ExitCode;
        }
    }
}
