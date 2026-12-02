using System;
using System.IO;
using System.Text;
using System.Linq;
using System.Collections.Generic;
using System.Diagnostics;
using System.Security.Cryptography;
using System.Text.RegularExpressions;
using System.Threading;
using System.Threading.Tasks;
using System.Drawing;
using System.Windows.Forms;
using System.Web.Script.Serialization;
using Microsoft.Win32;

// Only this wrapper's files live in the selected profile directory. The original
// assembler, runtime marker and source-package verification are left unchanged.
public static class CoopSetup {
    public const string ConfigName = "launcher.json";
    public const string LauncherDir = "_CoopLauncher";
    static readonly UTF8Encoding Utf8 = new UTF8Encoding(false, true);
    public static string Full(string p) { return Path.GetFullPath(p).TrimEnd(Path.DirectorySeparatorChar); }
    static bool Within(string a, string b) { return a.Equals(b,StringComparison.OrdinalIgnoreCase) || a.StartsWith(b + "\\",StringComparison.OrdinalIgnoreCase); }
    static bool Overlap(string a, string b) { return Within(a,b) || Within(b,a); }
    public static void NoLinks(string path) {
        for(string p=Path.GetFullPath(path); !String.IsNullOrEmpty(p); p=Path.GetDirectoryName(p))
            if ((File.Exists(p)||Directory.Exists(p)) && (File.GetAttributes(p)&FileAttributes.ReparsePoint)!=0) throw new IOException("Reparse point is not allowed");
    }
    public static void ValidateProfiles(string profileInput, string targetInput, string gameInput, string bundleInput) {
        if (String.IsNullOrWhiteSpace(profileInput)||String.IsNullOrWhiteSpace(targetInput)) throw new ArgumentException("Choose both folders");
        string profiles=Full(profileInput), target=Full(targetInput);
        NoLinks(profiles); NoLinks(target);
        if (Overlap(profiles,target)) throw new IOException("Profiles must be separate from runtime");
        if (!String.IsNullOrEmpty(gameInput) && Overlap(profiles,Full(Path.GetDirectoryName(Full(gameInput))))) throw new IOException("Profiles overlap original installation");
        if (!String.IsNullOrEmpty(bundleInput) && Overlap(profiles,Full(bundleInput))) throw new IOException("Profiles overlap source bundle");
        string roaming=Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData);
        foreach(string p in new[]{Path.Combine(roaming,"Hypnostasis"),Path.Combine(roaming,"Godot","app_userdata","Hypnostasis")})
            if (Overlap(profiles,Full(p))) throw new IOException("Profiles overlap original save location");
        if (File.Exists(profiles)) throw new IOException("Profile path is a file");
        if (!Directory.Exists(profiles) && !Directory.Exists(Path.GetDirectoryName(profiles))) throw new IOException("Profile parent must already exist");
    }
    public static Dictionary<string,object> ReadConfig(string config) {
        NoLinks(config);
        var d=new JavaScriptSerializer().Deserialize<Dictionary<string,object>>(File.ReadAllText(config,Utf8));
        if (Convert.ToString(d["kind"])!="HypnostasisCoop.Launcher.v1") throw new IOException("Unknown launcher configuration");
        if (!Full(Path.GetDirectoryName(Path.GetDirectoryName(config))).Equals(Full(Convert.ToString(d["profiles"])),StringComparison.OrdinalIgnoreCase)) throw new IOException("Launcher configuration moved");
        return d;
    }
    public static string SourceGame(string target) {
        string marker=Path.Combine(Full(target),".hypnostasis-coop-install.json");
        if (!File.Exists(marker)) return "";
        NoLinks(marker);
        var d=new JavaScriptSerializer().Deserialize<Dictionary<string,object>>(File.ReadAllText(marker,Utf8));
        return Convert.ToString(d["source_game"]);
    }
    static string HashText(string s) { using(var sha=SHA256.Create()) return BitConverter.ToString(sha.ComputeHash(Utf8.GetBytes(s))).Replace("-",""); }
    public static T Exclusive<T>(string target, Func<T> work) {
        using(var mutex=new Mutex(false,"Local\\HypnostasisCoopSetup-"+HashText(Full(target).ToLowerInvariant()))) {
            bool owns=false;
            try { try { owns=mutex.WaitOne(0); } catch(AbandonedMutexException) { owns=true; }
                if (!owns) throw new IOException("Another operation is using this installation");
                return work();
            } finally { if(owns) mutex.ReleaseMutex(); }
        }
    }
    public static string Install(string game,string bundle,string target,string profiles,string tools) {
        ValidateProfiles(profiles,target,game,bundle);
        string launcher=Path.Combine(Full(profiles),LauncherDir);
        if (Directory.Exists(launcher)||File.Exists(launcher)) throw new IOException("Launcher already exists; choose a new profile folder or use existing manager");
        foreach(string name in new[]{"启动合作版.cmd","管理合作版.cmd"})
            if (File.Exists(Path.Combine(profiles,name))||Directory.Exists(Path.Combine(profiles,name))) throw new IOException("Launcher entry already exists");
        return Exclusive<string>(target,delegate {
            string result=CoopLocalBuilder.Install(game,bundle,target);
            try { CreateLauncher(target,profiles,tools); }
            catch(Exception e) { throw new IOException("Runtime installed but launcher setup failed. "+e.Message,e); }
            return result;
        });
    }
    // The loader copies only our source tools. No game EXE/PCK/DLL or assets.
    public static void CreateLauncher(string target,string profiles,string tools) {
        string original=SourceGame(target);
        ValidateProfiles(profiles,target,original,Path.GetDirectoryName(Full(tools)));
        string root=Full(profiles), launcher=Path.Combine(root,LauncherDir);
        if (Directory.Exists(launcher)||File.Exists(launcher)) throw new IOException("Launcher already exists");
        NoLinks(root);
        Directory.CreateDirectory(root);
        Directory.CreateDirectory(launcher);
        foreach(string name in new[]{"LocalBuilder.cs","InstallerUi.cs","CoopSetupProgram.cs","Coop-Setup.ps1","Coop-Local.ps1","CoopSetup.exe"}) {
            string source=Path.Combine(tools,name); NoLinks(source);
            File.Copy(source,Path.Combine(launcher,name),false);
        }
        var data=new Dictionary<string,object>{{"kind","HypnostasisCoop.Launcher.v1"},{"target",Full(target)},{"profiles",root},{"profile","friends"}};
        File.WriteAllText(Path.Combine(launcher,ConfigName),new JavaScriptSerializer().Serialize(data),Utf8);
        WriteEntry(Path.Combine(root,"启动合作版.cmd"),"Launch");
        WriteEntry(Path.Combine(root,"管理合作版.cmd"),"Uninstall");
    }
    static void WriteEntry(string path,string mode) {
        string cmd="@echo off\r\nstart \"\" \"%~dp0_CoopLauncher\\CoopSetup.exe\" -Mode "+mode+" -Config \"%~dp0_CoopLauncher\\launcher.json\"\r\n";
        using(var stream=new FileStream(path,FileMode.CreateNew,FileAccess.Write)) { byte[] bytes=Encoding.ASCII.GetBytes(cmd); stream.Write(bytes,0,bytes.Length); }
    }
    public static int Launch(string target,string profiles,bool headless,string[] args) {
        ValidateProfiles(profiles,target,SourceGame(target),null);
        return Exclusive<int>(target,delegate { return CoopLocalBuilder.Launch(target,profiles,"friends",headless,args); });
    }
    public static void Uninstall(string target) { Exclusive<int>(target,delegate { CoopLocalBuilder.Uninstall(target); return 0; }); }
    public static string[] DiscoverGames() {
        var roots=new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        foreach(var hive in new[]{Registry.CurrentUser,Registry.LocalMachine}) foreach(string key in new[]{"Software\\Valve\\Steam","Software\\WOW6432Node\\Valve\\Steam"}) {
            try { using(var k=hive.OpenSubKey(key)) if(k!=null) foreach(string value in new[]{"SteamPath","InstallPath"}) { string p=k.GetValue(value) as string; if(!String.IsNullOrEmpty(p)) roots.Add(p); } } catch { }
        }
        foreach(string root in roots.ToArray()) {
            string vdf=Path.Combine(root,"steamapps","libraryfolders.vdf");
            try { if(File.Exists(vdf)) foreach(Match m in Regex.Matches(File.ReadAllText(vdf),"\"path\"\\s*\"([^\"]+)\"")) roots.Add(m.Groups[1].Value.Replace("\\\\","\\")); } catch { }
        }
        var found=new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        foreach(string root in roots) {
            string apps=Path.Combine(root,"steamapps");
            var dirs=new HashSet<string>(StringComparer.OrdinalIgnoreCase){"Hypnostasis"};
            try { if(Directory.Exists(apps)) foreach(string manifest in Directory.GetFiles(apps,"appmanifest_*.acf")) {
                string txt=File.ReadAllText(manifest);
                if(!Regex.IsMatch(txt,"\"name\"\\s*\"Hypnostasis\"",RegexOptions.IgnoreCase)) continue;
                Match m=Regex.Match(txt,"\"installdir\"\\s*\"([^\"]+)\"");
                if(m.Success && m.Groups[1].Value.IndexOfAny(new[]{'\\','/',':'})<0) dirs.Add(m.Groups[1].Value);
            } } catch { }
            foreach(string dir in dirs) foreach(string rel in new[]{"hypnostasis\\hypnostasis.exe","hypnostasis.exe"}) {
                string p=Path.Combine(apps,"common",dir,rel); if(File.Exists(p)) found.Add(Full(p));
            }
        }
        return found.OrderBy(x=>x).ToArray();
    }
    public static string Friendly(Exception e) {
        string s=e.ToString();
        if(s.Contains("Runtime installed but launcher")) return "合作版已安装，但创建启动入口失败。可切换到“启动”页启动；请检查存档目录的写入权限。";
        if(s.Contains("Game build differs")) return "当前游戏版本尚不支持。此开发版需要 Steam build 27079425；请向提供 mod 的朋友确认兼容版本。";
        if(s.Contains("Target already exists")||s.Contains("Target appeared")) return "安装目录已经存在。请选择新的空位置；已有合作版请用“启动”页打开。";
        if(s.Contains("Launcher already exists")||s.Contains("Launcher entry already exists")) return "这个存档文件夹已有合作版入口。请使用其中的管理入口，或为本次安装选择新的文件夹。";
        if(s.Contains("Another operation")) return "这份合作版正在运行或处理操作。请先退出游戏或关闭另一个管理窗口。";
        if(s.Contains("Profiles")||s.Contains("overlap")||s.Contains("Reparse point")) return "请选择独立的普通文件夹。程序、合作存档、原游戏和开发包不能互相嵌套，也不能使用链接目录。";
        if(s.Contains("parent must already exist")||s.Contains("Parent must")) return "上一级文件夹不存在。请用“浏览”选择已有文件夹，再填写新的安装目录名。";
        if(s.Contains("inventory changed")||s.Contains("Unexpected directory")||s.Contains("Runtime file changed")) return "合作版目录有新增或改动文件，已停止卸载。请先自行备份并检查这些文件。";
        if(s.Contains("Bundle hash")||s.Contains("index hash")||s.Contains("Missing patch")||s.Contains("Unlisted/changed")) return "开发包不完整或被改动。请重新完整解压同一版本的开发包。";
        if(s.Contains("Runtime file hash")) return "合作版文件已改变。请保留存档，用完整开发包安装到新目录。";
        if(s.Contains(".hypnostasis-coop-install.json")||s.Contains("Not the marked")||s.Contains("Launcher configuration moved")) return "所选目录不是完整的合作版安装位置，或曾被移动。请重新选择原合作版目录。";
        if(e is UnauthorizedAccessException || s.Contains("UnauthorizedAccess")) return "没有写入权限。请选择你自己的普通文件夹，不需要以管理员身份运行。";
        if(e is FileNotFoundException || e is DirectoryNotFoundException) return "找不到所选文件或目录。请重新选择原游戏或完整解压的开发包。";
        return "操作未完成。请检查磁盘空间和文件夹权限；可点击“查看详情”复制错误给提供 mod 的朋友。";
    }
}

public class CoopSetupForm : Form {
    readonly string tools,bundle;
    readonly TextBox game=new TextBox(), target=new TextBox(), profiles=new TextBox();
    readonly TabControl tabs=new TabControl();
    readonly Label intro=new Label(), status=new Label();
    readonly ProgressBar progress=new ProgressBar();
    readonly Button action=new Button(), openProfiles=new Button();
    readonly LinkLabel details=new LinkLabel();
    readonly TableLayoutPanel fields=new TableLayoutPanel();
    readonly System.Windows.Forms.Timer timer=new System.Windows.Forms.Timer();
    Task<int> job;
    string lastDetail="",runningMode="";
    string Mode { get { return tabs.SelectedIndex==0?"Install":tabs.SelectedIndex==1?"Launch":"Uninstall"; } }
    public CoopSetupForm(string toolsPath,string mode,string targetPath,string profilePath,string config) {
        tools=CoopSetup.Full(toolsPath); bundle=Path.GetDirectoryName(tools);
        Text="Hypnostasis 合作版 · 开发版"; StartPosition=FormStartPosition.CenterScreen;
        ClientSize=new Size(760,550); MinimumSize=new Size(760,570); AutoScaleMode=AutoScaleMode.Dpi;
        Font=new Font("Microsoft YaHei UI",10); BackColor=Color.FromArgb(248,249,251);
        var layout=new TableLayoutPanel{Dock=DockStyle.Fill,Padding=new Padding(26,20,26,18),ColumnCount=1,RowCount=8};
        layout.RowStyles.Add(new RowStyle(SizeType.Absolute,40)); layout.RowStyles.Add(new RowStyle(SizeType.Absolute,50));
        layout.RowStyles.Add(new RowStyle(SizeType.Absolute,45)); layout.RowStyles.Add(new RowStyle(SizeType.Absolute,168));
        layout.RowStyles.Add(new RowStyle(SizeType.Absolute,62)); layout.RowStyles.Add(new RowStyle(SizeType.Absolute,12));
        layout.RowStyles.Add(new RowStyle(SizeType.Absolute,47)); layout.RowStyles.Add(new RowStyle(SizeType.Percent,100));
        Controls.Add(layout);
        layout.Controls.Add(new Label{Text="和朋友一起进入 Hypnostasis",Font=new Font(Font.FontFamily,17,FontStyle.Bold),AutoSize=true,Dock=DockStyle.Fill},0,0);
        layout.Controls.Add(new Label{Text="本地合作 mod · 2–4 人 · 尚在开发测试\r\n需要你已购买并安装原游戏，启动时请保持 Steam 运行。",Dock=DockStyle.Fill,ForeColor=Color.FromArgb(75,82,92)},0,1);
        tabs.Dock=DockStyle.Fill; tabs.ItemSize=new Size(110,30); tabs.SizeMode=TabSizeMode.Fixed;
        foreach(string label in new[]{"安装","启动","卸载"}) tabs.TabPages.Add(new TabPage(label));
        layout.Controls.Add(tabs,0,2);
        fields.Dock=DockStyle.Fill; fields.ColumnCount=3; fields.RowCount=3;
        fields.ColumnStyles.Add(new ColumnStyle(SizeType.Absolute,116)); fields.ColumnStyles.Add(new ColumnStyle(SizeType.Percent,100)); fields.ColumnStyles.Add(new ColumnStyle(SizeType.Absolute,78));
        AddField(0,"原游戏 EXE",game,delegate { PickGame(); });
        AddField(1,"合作版程序",target,delegate { PickFolder(target,Mode=="Install"); });
        AddField(2,"合作存档",profiles,delegate { PickFolder(profiles,false); });
        layout.Controls.Add(fields,0,3);
        intro.Dock=DockStyle.Fill; intro.ForeColor=Color.FromArgb(55,65,80); layout.Controls.Add(intro,0,4);
        progress.Dock=DockStyle.Fill; progress.Visible=false; progress.Style=ProgressBarStyle.Marquee; layout.Controls.Add(progress,0,5);
        var buttons=new FlowLayoutPanel{Dock=DockStyle.Fill,FlowDirection=FlowDirection.LeftToRight,Padding=new Padding(0,6,0,0)};
        action.Size=new Size(174,34); action.BackColor=Color.FromArgb(35,79,115); action.ForeColor=Color.White; action.FlatStyle=FlatStyle.Flat;
        action.Click+=delegate { BeginOperation(); }; buttons.Controls.Add(action);
        openProfiles.Text="打开存档文件夹"; openProfiles.Size=new Size(158,34); openProfiles.Click+=delegate { OpenProfiles(); }; buttons.Controls.Add(openProfiles);
        details.Text="查看详情"; details.AutoSize=true; details.Margin=new Padding(15,8,0,0); details.LinkClicked+=delegate { ShowDetails(); }; buttons.Controls.Add(details);
        layout.Controls.Add(buttons,0,6); status.Dock=DockStyle.Fill; status.Padding=new Padding(0,8,0,0); layout.Controls.Add(status,0,7);
        string docs=Environment.GetFolderPath(Environment.SpecialFolder.MyDocuments);
        target.Text=String.IsNullOrEmpty(targetPath)?Path.Combine(docs,"HypnostasisCoop"):targetPath;
        profiles.Text=String.IsNullOrEmpty(profilePath)?target.Text+".profiles":profilePath;
        if(!String.IsNullOrEmpty(config)) { var data=CoopSetup.ReadConfig(config); target.Text=Convert.ToString(data["target"]); profiles.Text=Convert.ToString(data["profiles"]); }
        string[] detected=CoopSetup.DiscoverGames(); if(detected.Length>0) game.Text=detected[0];
        if(File.Exists(Path.Combine(target.Text,".hypnostasis-coop-install.json"))) game.Text=CoopSetup.SourceGame(target.Text);
        status.Text=detected.Length>0?"已找到本机 Steam 游戏。安装前会自动检查兼容版本。":"未自动找到原游戏，请点击原游戏旁的“浏览”。";
        tabs.SelectedIndex=mode=="Launch"?1:mode=="Uninstall"?2:0;
        tabs.SelectedIndexChanged+=delegate { UpdateMode(); }; UpdateMode();
        timer.Interval=150; timer.Tick+=delegate { Poll(); }; timer.Start();
        FormClosing+=delegate(object sender,FormClosingEventArgs e) { if(job!=null) { e.Cancel=true; status.Text=runningMode=="Launch"?"请先退出游戏，再关闭管理窗口；现在可以最小化。":"操作进行中，请等它完成后再关闭窗口。"; } };
    }
    void AddField(int row,string title,TextBox box,EventHandler browse) {
        fields.RowStyles.Add(new RowStyle(SizeType.Absolute,54));
        fields.Controls.Add(new Label{Text=title,Dock=DockStyle.Fill,TextAlign=ContentAlignment.MiddleLeft},0,row);
        box.Dock=DockStyle.Fill; box.Margin=new Padding(0,13,8,8); fields.Controls.Add(box,1,row);
        var button=new Button{Text="浏览…",Dock=DockStyle.Fill,Margin=new Padding(0,10,0,9)}; button.Click+=browse; fields.Controls.Add(button,2,row);
    }
    void UpdateMode() {
        bool install=Mode=="Install";
        action.Enabled=job==null;
        fields.GetControlFromPosition(0,0).Enabled=install; game.Enabled=install; fields.GetControlFromPosition(2,0).Enabled=install;
        profiles.Enabled=Mode!="Uninstall"; fields.GetControlFromPosition(2,2).Enabled=Mode!="Uninstall";
        action.Text=install?"安装独立合作版":Mode=="Launch"?"启动合作版":"卸载合作版程序";
        intro.Text=install?"会创建新的独立程序目录，不改原版游戏和 Steam 启动项。\r\n合作存档单独保存；完成后其中会有可双击的启动入口。":Mode=="Launch"?"使用独立合作存档启动。请让朋友使用相同版本的 mod。\r\n游戏运行时可最小化此窗口，退出游戏后即可关闭。":"仅删除已验证的合作版程序文件。\r\n保留合作存档、启动入口和原版游戏。没有就地更新操作。";
        if(!install) status.Text=Directory.Exists(target.Text)?"选择合作版程序目录后继续。":"合作版程序目录不存在。请重新选择，或使用开发包安装新版本。";
        if(install && !File.Exists(Path.Combine(bundle,"package.json"))) { action.Enabled=false; status.Text="安装新版本请打开完整开发包中的“安装合作版”入口。"; }
    }
    void PickGame() { using(var dialog=new OpenFileDialog{Title="选择 Steam 安装的 hypnostasis.exe",Filter="Hypnostasis|hypnostasis.exe|可执行文件|*.exe",CheckFileExists=true}) if(dialog.ShowDialog(this)==DialogResult.OK) game.Text=dialog.FileName; }
    void PickFolder(TextBox field,bool newTarget) { using(var dialog=new FolderBrowserDialog{Description=newTarget?"选择安装位置的上一级文件夹；将创建 HypnostasisCoop 子目录。":"选择独立文件夹",ShowNewFolderButton=true}) { if(Directory.Exists(field.Text)) dialog.SelectedPath=field.Text; if(dialog.ShowDialog(this)==DialogResult.OK) field.Text=newTarget?Path.Combine(dialog.SelectedPath,"HypnostasisCoop"):dialog.SelectedPath; } }
    void BeginOperation() {
        if(job!=null) return;
        string mode=Mode,t=target.Text.Trim(),p=profiles.Text.Trim(),g=game.Text.Trim();
        if(mode=="Uninstall" && MessageBox.Show(this,"将卸载这份合作版程序：\r\n"+t+"\r\n\r\n合作存档会保留。继续吗？","卸载合作版",MessageBoxButtons.YesNo,MessageBoxIcon.Question)!=DialogResult.Yes) return;
        runningMode=mode; lastDetail=""; progress.Visible=true; fields.Enabled=false; tabs.Enabled=false; action.Enabled=false;
        status.Text=mode=="Install"?"正在校验并组装合作版，请稍候…":mode=="Launch"?"正在校验并启动。进入游戏后可最小化此窗口。":"正在核对并卸载合作版程序…";
        job=Task.Run<int>(delegate {
            if(mode=="Install") { CoopSetup.Install(g,bundle,t,p,tools); return 0; }
            if(mode=="Launch") return CoopSetup.Launch(t,p,false,new string[0]);
            CoopSetup.Uninstall(t); return 0;
        });
    }
    void Poll() {
        if(job==null||!job.IsCompleted) return;
        Task<int> done=job; job=null; progress.Visible=false; fields.Enabled=true; tabs.Enabled=true; action.Enabled=true; UpdateMode();
        if(done.IsFaulted) { Exception e=done.Exception.Flatten().InnerExceptions[0]; lastDetail=e.ToString(); status.ForeColor=Color.FromArgb(150,46,35); status.Text=CoopSetup.Friendly(e); return; }
        status.ForeColor=Color.FromArgb(26,95,60);
        if(runningMode=="Install") { tabs.SelectedIndex=1; status.Text="安装完成。可立即启动；下次双击合作存档文件夹中的“启动合作版”。"; }
        else if(runningMode=="Uninstall") status.Text="合作版程序已卸载。合作存档和启动入口已保留。";
        else { status.Text=done.Result==0?"游戏已退出。合作存档保存在所选文件夹。":"游戏未正常退出。请确认 Steam 正在运行；详情中可找到游戏日志。"; lastDetail="Game exit code: "+done.Result+"\r\n"+Path.Combine(profiles.Text,"friends","logs","process.log"); }
    }
    void OpenProfiles() { try { if(Directory.Exists(profiles.Text)) Process.Start(new ProcessStartInfo{FileName=CoopSetup.Full(profiles.Text),UseShellExecute=true}); else status.Text="存档文件夹尚未创建，安装成功后即可打开。"; } catch(Exception e) { lastDetail=e.ToString(); status.Text=CoopSetup.Friendly(e); } }
    void ShowDetails() { using(var form=new Form{Text="操作详情",Size=new Size(720,400),StartPosition=FormStartPosition.CenterParent}) { var text=new TextBox{Multiline=true,ReadOnly=true,ScrollBars=ScrollBars.Both,Dock=DockStyle.Fill,Text=String.IsNullOrEmpty(lastDetail)?"尚无错误。游戏日志位于：\r\n"+Path.Combine(profiles.Text,"friends","logs"):lastDetail}; form.Controls.Add(text); form.ShowDialog(this); } }
}
