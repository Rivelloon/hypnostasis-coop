using System;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Text;
using System.Web.Script.Serialization;
using System.Windows.Forms;

// Stable, game-build-independent entry. Steam's %command% supplies the current
// original executable (including after library moves). Never call Steam again.
public static class SteamBridge {
    public const int Protocol = 1;
    public class Pointer { public string kind, worker, worker_sha256; public int protocol; }
    public static string Quote(string value) {
        var b = new StringBuilder("\""); int slashes = 0;
        foreach (char c in value) {
            if (c == '\\') { slashes++; continue; }
            if (c == '"') { b.Append('\\', slashes * 2 + 1); b.Append(c); }
            else { b.Append('\\', slashes); b.Append(c); }
            slashes = 0;
        }
        b.Append('\\', slashes * 2); return b.Append('"').ToString();
    }
    public static string Hash(string path) {
        using (var f = File.OpenRead(path)) using (var h = System.Security.Cryptography.SHA256.Create())
            return BitConverter.ToString(h.ComputeHash(f)).Replace("-", "").ToLowerInvariant();
    }
    [STAThread] public static void Main(string[] args) {
        try {
            bool uninstall=args.Length==1 && args[0]=="--uninstall";
            if (!uninstall && (args.Length == 0 || !String.Equals(Path.GetFileName(args[0]), "hypnostasis.exe", StringComparison.OrdinalIgnoreCase)))
                throw new IOException("请从 Steam 的梦廻症页面启动游戏；此文件不是独立安装器。");
            string root = Path.GetFullPath(AppDomain.CurrentDomain.BaseDirectory);
            var p = new JavaScriptSerializer().Deserialize<Pointer>(File.ReadAllText(Path.Combine(root, "worker.json")));
            if (p.kind != "HypnostasisCoop.BridgeWorker.v1" || p.protocol > Protocol) throw new IOException("启动维护程序需要重新安装最新版。");
            string worker = Path.GetFullPath(Path.Combine(root, p.worker));
            if (!worker.StartsWith(root, StringComparison.OrdinalIgnoreCase) || Hash(worker) != p.worker_sha256)
                throw new IOException("启动维护程序损坏，请重新运行一键安装。");
            using (var process = Process.Start(new ProcessStartInfo(worker,
                (uninstall ? "--bridge-uninstall " + Quote(root) : "--bridge-run " + Quote(root) + " " + String.Join(" ", args.Select(Quote)))) {
                    UseShellExecute = false, WorkingDirectory = Environment.CurrentDirectory })) {
                process.WaitForExit(); Environment.ExitCode = process.ExitCode;
            }
        } catch (Exception e) { MessageBox.Show(e.Message, "Hypnostasis 联机启动未完成"); Environment.ExitCode = 1; }
    }
}
