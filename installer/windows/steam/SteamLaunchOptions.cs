using System;
using System.IO;
using System.Linq;
using System.Text;
using System.Collections.Generic;
using System.Diagnostics;
using Microsoft.Win32;

// Edits only this game's LaunchOptions token; no rewriting other games/accounts.
// Steam must be closed because it otherwise overwrites localconfig from memory.
public static class SteamLaunchOptions {
    class Node { public string key, value; public int start, end, valueStart, valueEnd, close; public List<Node> children; }
    class Parser {
        readonly string text; int i;
        public Parser(string s) { text=s; }
        void Space() { while(i<text.Length) { if(char.IsWhiteSpace(text[i]) || text[i]=='\ufeff') {i++;continue;} if(i+1<text.Length && text[i]=='/' && text[i+1]=='/') {while(i<text.Length && text[i]!='\n')i++;continue;} break;} }
        string Token() {
            Space(); if(i>=text.Length)throw new InvalidDataException("Steam 配置不完整。");
            var b=new StringBuilder();
            if(text[i]=='"') {i++;while(i<text.Length) {char c=text[i++];if(c=='"')return b.ToString();if(c=='\\' && i<text.Length && (text[i]=='\\' || text[i]=='"'))c=text[i++];b.Append(c);}throw new InvalidDataException("Steam 配置字符串不完整。");}
            while(i<text.Length && !char.IsWhiteSpace(text[i]) && text[i]!='{' && text[i]!='}')b.Append(text[i++]);
            if(b.Length==0)throw new InvalidDataException("Steam 配置格式错误。");return b.ToString();
        }
        public List<Node> Nodes(bool inner=false) {
            var result=new List<Node>();while(true) { Space();if(i==text.Length) {if(inner)throw new InvalidDataException("Steam 配置括号不完整。");return result;}
                if(text[i]=='}') {if(!inner)throw new InvalidDataException("Steam 配置括号错误。");return result;}
                var n=new Node{start=i};n.key=Token();Space();
                if(i<text.Length && text[i]=='{') {i++;n.children=Nodes(true);n.close=i++;}
                else {n.valueStart=i;n.value=Token();n.valueEnd=i;}
                n.end=i;result.Add(n);
            }
        }
    }
    static Node Unique(List<Node> nodes,string key) {var found=nodes.Where(n=>String.Equals(n.key,key,StringComparison.OrdinalIgnoreCase)).ToArray();if(found.Length>1)throw new InvalidDataException("Steam 配置存在重复键："+key);return found.SingleOrDefault();}
    static Node Apps(string text) {
        var nodes=new Parser(text).Nodes();Node n=null;
        foreach(string key in new[]{"UserLocalConfigStore","Software","Valve","Steam","apps"}) {
            n=Unique(nodes,key);if(n==null)return null;if(n.children==null)throw new InvalidDataException("Steam 配置节点不是对象。");nodes=n.children;
        }return n;
    }
    static Node App(string text) {var apps=Apps(text);return apps==null?null:Unique(apps.children,"3611760");}
    static string Escape(string s) {return "\""+s.Replace("\\","\\\\").Replace("\"","\\\"")+"\"";}
    public static string Read(string text) {var app=App(text);if(app==null){if(Apps(text)==null)throw new IOException("Steam 本机配置尚未初始化，请先登录 Steam。");return null;}var n=Unique(app.children,"LaunchOptions");return n==null?null:n.value;}
    public static string Replace(string text,string value) {
        var app=App(text);if(app==null){var apps=Apps(text);if(apps==null)throw new IOException("Steam 本机配置尚未初始化。");return value==null?text:text.Insert(apps.close,"\t\"3611760\"\n\t{\n\t\t\"LaunchOptions\"\t"+Escape(value)+"\n\t}\n");}var n=Unique(app.children,"LaunchOptions");
        if(n==null)return value==null?text:text.Insert(app.close,"\t\"LaunchOptions\"\t\t"+Escape(value)+"\n\t");
        if(value==null)return text.Remove(n.start,n.end-n.start);
        return text.Substring(0,n.valueStart)+Escape(value)+text.Substring(n.valueEnd);
    }
    public static string SteamRoot() {using(var k=Registry.CurrentUser.OpenSubKey(@"Software\Valve\Steam")) {var v=k==null?null:Convert.ToString(k.GetValue("SteamPath"));if(String.IsNullOrEmpty(v))throw new IOException("找不到当前用户的 Steam，请先登录 Steam。");return Path.GetFullPath(v);}}
    public static string[] Configs(string steam) {
        string dir=Path.Combine(steam,"userdata");if(!Directory.Exists(dir))throw new IOException("Steam 尚无本机账号资料，请先登录并启动一次游戏。");
        return Directory.GetDirectories(dir).Where(d=>System.Text.RegularExpressions.Regex.IsMatch(Path.GetFileName(d),"^[0-9]+$")).Select(d=>Path.Combine(d,"config/localconfig.vdf")).Where(File.Exists).Where(p=>Apps(File.ReadAllText(p))!=null).ToArray();
    }
    public static bool Running() {return Process.GetProcessesByName("steam").Any(p=>{p.Dispose();return true;});}
    public static void RequireClosed(string steam) {foreach(var p in Process.GetProcessesByName("steam"))using(p){string path=null;try{path=p.MainModule.FileName;}catch{throw new IOException("无法核对 Steam 进程，请先退出 Steam。");}if(String.Equals(path,Path.Combine(steam,"steam.exe"),StringComparison.OrdinalIgnoreCase))throw new IOException("请先退出 Steam，再重试。");}}
    public static void RequireClosed() {if(Running())throw new IOException("请先从 Steam 菜单选择退出，再重试。无需卸载游戏或删除存档。");}
    public static void CloseSteam(string steam) {
        using(var p=Process.Start(new ProcessStartInfo(Path.Combine(steam,"steam.exe"),"-shutdown"){UseShellExecute=false,CreateNoWindow=true})) {}
        var timer=Stopwatch.StartNew();while(Running() && timer.ElapsedMilliseconds<45000)System.Threading.Thread.Sleep(200);RequireClosed();
    }
    public static string Wrapped(string bridge,string original) {
        original=original??"";
        if(original.IndexOf("%command%",StringComparison.OrdinalIgnoreCase)>=0 || original.IndexOf("--main-pack",StringComparison.OrdinalIgnoreCase)>=0 || original.IndexOf("--path",StringComparison.OrdinalIgnoreCase)>=0)
            throw new IOException("现有 Steam 启动选项包含自定义启动器或资源包。为避免覆盖，请先在游戏属性中清除此冲突选项，再重试；其他参数会保留。");
        return SteamBridge.Quote(bridge)+" %command%"+(original.Length==0?"":" "+original);
    }
}
