using System;
using System.Diagnostics;
using System.IO;
using System.Windows.Forms;

internal static class Launcher
{
    [STAThread]
    static int Main(string[] args)
    {
        try
        {
            string root = AppDomain.CurrentDomain.BaseDirectory;
            string local = Path.Combine(root, ".build-local");
            string engine = "Godot_v4.3-stable_mono_win64";
            string project = Path.Combine(root, "godot_project");
            string data = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "SimLab");
            Directory.CreateDirectory(data);
            string options = "--path \"" + project + "\"";
            if (args.Length != 0)
            {
                if (args.Length != 1 || !String.Equals(Path.GetExtension(args[0]), ".simlab", StringComparison.OrdinalIgnoreCase)
                    || !File.Exists(args[0]))
                    throw new ArgumentException("请选择一个存在的 .simlab 工程文件。");
                options += " -- \"--project=" + Path.GetFullPath(args[0]) + "\"";
            }
            var info = new ProcessStartInfo(Path.Combine(local, engine, engine + ".exe"), options);
            info.WorkingDirectory = root;
            info.UseShellExecute = false;
            info.CreateNoWindow = true;
            var env = info.EnvironmentVariables;
            env["SIMLAB_DATA_DIR"] = data;
            env.Remove("SIMLAB_VERIFY_RUN");
            env["DOTNET_ROOT_X64"] = env["DOTNET_ROOT"] = Path.Combine(local, "dotnet");
            env["DOTNET_MULTILEVEL_LOOKUP"] = "0";
            env["PATH"] = String.Join(";", Path.Combine(local, "python"), Path.Combine(local, "llvm", "bin"),
                env["DOTNET_ROOT"], Path.Combine(project, "bin"), env["PATH"]);
            using (var app = Process.Start(info))
            {
                app.WaitForExit();
                return app.ExitCode;
            }
        }
        catch (Exception error)
        {
            MessageBox.Show(error.Message, "SimLab · 启动失败", MessageBoxButtons.OK, MessageBoxIcon.Error);
            return 1;
        }
    }
}
