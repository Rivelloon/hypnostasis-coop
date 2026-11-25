using System;
using System.IO;
using System.Reflection;
using System.Windows.Forms;
public static class CoopSetupProgram {
    [STAThread]
    public static void Main(string[] args) {
        Application.EnableVisualStyles();
        Application.SetCompatibleTextRenderingDefault(false);
        try {
            string mode="Install",target=null,profiles=null,config=null;
            for(int i=0;i<args.Length;i++) {
                if(i+1>=args.Length) throw new ArgumentException("Missing launcher argument");
                string value=args[++i];
                switch(args[i-1].ToLowerInvariant()) {
                    case "-mode": mode=value; break;
                    case "-target": target=value; break;
                    case "-profileroot": profiles=value; break;
                    case "-config": config=value; break;
                    default: throw new ArgumentException("Unknown launcher argument");
                }
            }
            if(mode!="Install"&&mode!="Launch"&&mode!="Uninstall") throw new ArgumentException("Unknown launcher mode");
            Application.Run(new CoopSetupForm(Path.GetDirectoryName(Assembly.GetExecutingAssembly().Location),mode,target,profiles,config));
        } catch(Exception e) { MessageBox.Show(CoopSetup.Friendly(e),"Hypnostasis 合作版",MessageBoxButtons.OK,MessageBoxIcon.Error); }
    }
}
