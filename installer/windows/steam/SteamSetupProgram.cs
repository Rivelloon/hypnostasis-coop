using System;
using System.IO;
using System.Drawing;
using System.Windows.Forms;
using System.Threading.Tasks;

public class SteamSetupForm : Form {
    readonly bool uninstall;
    readonly ComboBox path = new ComboBox();
    readonly Button browse = new Button(), run = new Button();
    readonly TextBox details = new TextBox();
    readonly ProgressBar progress = new ProgressBar();
    bool busy;
    public SteamSetupForm(bool remove) {
        uninstall = remove;
        Text = remove ? "Hypnostasis 联机 Mod · 恢复单人版" : "Hypnostasis 联机 Mod · Steam 安装";
        Font = new Font("Microsoft YaHei UI", 10F); ClientSize = new Size(740, 460);
        AutoScaleMode = AutoScaleMode.Dpi; MinimumSize = new Size(740, 460); StartPosition = FormStartPosition.CenterScreen;
        var intro = new Label { Text = remove ? "恢复原版启动文件，保留全部存档。请先关闭游戏。" : "首次安装或更新已有联机版。更新后直接从 Steam 启动，继续使用原存档。\r\n适用 Steam build 27107930；请先关闭游戏；首次配置需退出 Steam。系统盘请留出 6 GB 空间。", AutoSize = false, Bounds = new Rectangle(20, 18, 700, 60) };
        path.SetBounds(20, 88, 590, 30); path.Anchor = AnchorStyles.Top | AnchorStyles.Left | AnchorStyles.Right;
        browse.Text = "浏览…"; browse.SetBounds(620, 87, 100, 32); browse.Anchor = AnchorStyles.Top | AnchorStyles.Right;
        run.Text = remove ? "卸载并恢复" : "安装 / 更新"; run.SetBounds(20, 137, 155, 36);
        progress.SetBounds(190, 144, 530, 22); progress.Anchor = AnchorStyles.Top | AnchorStyles.Left | AnchorStyles.Right;
        details.SetBounds(20, 190, 700, 245); details.Multiline = true; details.ReadOnly = true; details.ScrollBars = ScrollBars.Vertical;
        details.Anchor = AnchorStyles.Top | AnchorStyles.Left | AnchorStyles.Right | AnchorStyles.Bottom;
        Controls.AddRange(new Control[] { intro, path, browse, run, progress, details });
        browse.Click += delegate { using (var dialog = new OpenFileDialog { Filter = "游戏启动文件 (hypnostasis.exe)|hypnostasis.exe", Title = "选择 Steam 游戏目录中的 hypnostasis.exe" }) if (dialog.ShowDialog(this) == DialogResult.OK) path.Text = dialog.FileName; };
        run.Click += delegate { StartWork(); };
        FormClosing += delegate(object sender, FormClosingEventArgs e) { if (busy) { e.Cancel = true; Log("正在写入，请等待完成后关闭。"); } };
        try { path.Items.AddRange(SteamCoopInstaller.DiscoverGames()); } catch (Exception e) { Log("自动查找未完成，请手动浏览：" + e.Message); }
        if (path.Items.Count > 0) path.SelectedIndex = 0;
        Shown += delegate { if (path.Items.Count == 1) StartWork(); else Log("请选择游戏路径，然后点击上方按钮。"); };
    }
    void Log(string message) {
        if (InvokeRequired) { BeginInvoke(new Action<string>(Log), message); return; }
        details.AppendText(message + "\r\n\r\n");
    }
    async void StartWork() {
        if (busy || String.IsNullOrWhiteSpace(path.Text)) return;
        string game = path.Text.Trim(), bundle = Path.GetFullPath(Path.Combine(AppDomain.CurrentDomain.BaseDirectory, ".."));
        if (SteamLaunchOptions.Running() && MessageBox.Show(this,"安装需要正常退出 Steam，以保存联机启动选项。请先结束其他 Steam 游戏和下载。\n现在退出 Steam 并继续吗？","首次配置启动入口",MessageBoxButtons.OKCancel)!=DialogResult.OK) return;
        busy = true; run.Enabled = browse.Enabled = path.Enabled = false; progress.Style = ProgressBarStyle.Marquee;
        try {
            await Task.Run(delegate {
                string steam=SteamLaunchOptions.SteamRoot();
                if(SteamLaunchOptions.Running())SteamLaunchOptions.CloseSteam(steam);
                if(uninstall)SteamBridgeWorker.Uninstall(game,SteamBridgeWorker.Home,Log);
                else SteamBridgeWorker.Install(game,bundle,SteamBridgeWorker.Home,steam,Log);
            });
            progress.Style = ProgressBarStyle.Continuous; progress.Value = 100;
            Environment.ExitCode = 0;
            run.Text = "已完成";
            busy = false;
            if (!uninstall && Array.IndexOf(Environment.GetCommandLineArgs(), "--from-launcher") >= 0) Close();
        } catch (Exception e) {
            progress.Style = ProgressBarStyle.Continuous; progress.Value = 0;
            Log("操作未完成：" + e.Message + "\r\n请保留此窗口信息，按提示处理后重试。"); run.Enabled = true;
        } finally { busy = false; browse.Enabled = path.Enabled = true; }
    }
}
public static class SteamSetupProgram {
    [STAThread] public static void Main(string[] args) {
        if (Array.IndexOf(args,"--apply-update")>=0) { Environment.ExitCode=SteamAutoUpdate.Apply(args,true); return; }
        Environment.ExitCode = 1;
        Application.EnableVisualStyles(); Application.SetCompatibleTextRenderingDefault(false);
        Application.Run(new SteamSetupForm(Array.IndexOf(args, "--uninstall") >= 0));
    }
}
