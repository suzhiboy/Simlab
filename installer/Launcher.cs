using System;
using System.Diagnostics;
using System.IO;
using System.Net;
using System.Security.Cryptography;
using System.Threading.Tasks;
using System.Web.Script.Serialization;
using System.Text.RegularExpressions;
using System.Windows.Forms;

internal static class Launcher
{
    private const string CurrentVersion = "0.34.0";
    private const string Repository = "suzhiboy/Simlab";
    private const string ReleaseApi = "https://api.github.com/repos/" + Repository + "/releases/latest";
    private const int UpdateAvailable = 10;

    [STAThread]
    static int Main(string[] args)
    {
        try
        {
            bool probe = args.Length == 1 && args[0] == "--check-update";
            bool manual = args.Length == 1 && args[0] == "--update";
            if (probe || manual || (args.Length == 0 && ShouldCheckForUpdate()))
            {
                int result = CheckForUpdate(probe, manual);
                if (manual || probe) return result;
                if (result == UpdateAvailable) return 0;
            }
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

    private static readonly string Stamp = Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "SimLab", "update-check.txt");

    private static bool ShouldCheckForUpdate()
    {
        if (Environment.GetEnvironmentVariable("SIMLAB_UPDATE_DISABLED") == "1") return false;
        try { return DateTime.UtcNow - File.GetLastWriteTimeUtc(Stamp) >= TimeSpan.FromDays(1); }
        catch { return false; }
    }

    private static int CheckForUpdate(bool probe, bool manual)
    {
        bool installing = false;
        try
        {
            ServicePointManager.SecurityProtocol = SecurityProtocolType.Tls12;
            var check = Task.Run(() => LatestVersion());
            if (!check.Wait(manual || probe ? 12000 : 2500)) throw new TimeoutException("连接 GitHub 超时。");
            string tag = check.Result;
            if (!probe)
            {
                try
                {
                    Directory.CreateDirectory(Path.GetDirectoryName(Stamp));
                    File.WriteAllText(Stamp, DateTime.UtcNow.ToString("O"));
                }
                catch (IOException) { }
                catch (UnauthorizedAccessException) { }
            }
            if (tag == null)
            {
                if (manual) MessageBox.Show("当前版本 " + CurrentVersion + "，没有更新的正式版。", "SimLab 更新");
                return 0;
            }
            if (probe) return UpdateAvailable;
            if (MessageBox.Show("当前版本 " + CurrentVersion + "，发现新版本 " + tag +
                "。\n请先保存工程并关闭已打开的 SimLab。\n\n现在下载、校验并打开安装向导吗？",
                "SimLab 更新", MessageBoxButtons.YesNo, MessageBoxIcon.Information) != DialogResult.Yes) return 0;
            installing = true;
            return DownloadAndLaunch(tag) ? UpdateAvailable : 0;
        }
        catch (Exception error)
        {
            if (manual || installing)
                MessageBox.Show("更新未完成。\n" + error.GetBaseException().Message, "SimLab 更新",
                    MessageBoxButtons.OK, MessageBoxIcon.Warning);
            return 2;
        }
    }

    private sealed class Client : WebClient
    {
        public Client() { Headers[HttpRequestHeader.UserAgent] = "SimLab/" + CurrentVersion; }
        protected override WebRequest GetWebRequest(Uri address)
        {
            var request = base.GetWebRequest(address);
            request.Timeout = 10000;
            return request;
        }
    }

    private static string LatestVersion()
    {
        string endpoint = ReleaseApi;
#if UPDATE_TEST
        endpoint = Environment.GetEnvironmentVariable("SIMLAB_UPDATE_URL");
        if (!new Uri(endpoint).IsLoopback) throw new InvalidDataException();
#endif
        using (var client = new Client())
        {
            string json = client.DownloadString(endpoint);
            var release = new JavaScriptSerializer().Deserialize<System.Collections.Generic.Dictionary<string, object>>(json);
            if ((bool)release["draft"] || (bool)release["prerelease"]) return null;
            string tag = (string)release["tag_name"];
            if (!Regex.IsMatch(tag, @"\Av[0-9]+\.[0-9]+\.[0-9]+\z"))
                throw new InvalidDataException("发布版本号无效。");
            return new Version(tag.Substring(1)) > new Version(CurrentVersion) ? tag : null;
        }
    }

    internal static void Verify(string sums, string installer)
    {
        var entries = Regex.Matches(sums, @"(?im)^([0-9a-f]{64})[ \t]+\*?SimLab-Setup-x64\.exe[ \t]*\r?$");
        if (entries.Count != 1) throw new InvalidDataException("安装程序摘要缺失或重复。");
        using (var sha = SHA256.Create())
        using (var file = File.OpenRead(installer))
        {
            string actual = BitConverter.ToString(sha.ComputeHash(file)).Replace("-", "");
            if (!String.Equals(actual, entries[0].Groups[1].Value, StringComparison.OrdinalIgnoreCase))
                throw new InvalidDataException("安装程序 SHA-256 校验失败。");
        }
    }

    private static bool DownloadAndLaunch(string tag)
    {
        string url = "https://github.com/" + Repository + "/releases/download/" + tag + "/";
        string folder = Path.Combine(Path.GetTempPath(), "SimLab-" + Guid.NewGuid().ToString("N"));
        string installer = Path.Combine(folder, "SimLab-Setup-x64.exe");
        Directory.CreateDirectory(folder);
        bool launched = false;
        try
        {
            using (var dialog = new Form { Text = "正在下载并校验 SimLab " + tag, Width = 420, Height = 115,
                StartPosition = FormStartPosition.CenterScreen, MaximizeBox = false, FormBorderStyle = FormBorderStyle.FixedDialog })
            using (var client = new Client())
            {
                var bar = new ProgressBar { Dock = DockStyle.Top };
                dialog.Controls.Add(bar);
                dialog.Controls.Add(new Button { Text = "取消", Dock = DockStyle.Bottom, DialogResult = DialogResult.Cancel });
                Exception failure = null;
                client.DownloadProgressChanged += (sender, e) => bar.Value = Math.Max(0, Math.Min(100, e.ProgressPercentage));
                dialog.Shown += async delegate {
                    try
                    {
                        string sums = await client.DownloadStringTaskAsync(url + "SHA256SUMS.txt");
                        await client.DownloadFileTaskAsync(url + "SimLab-Setup-x64.exe", installer);
                        Verify(sums, installer);
                        dialog.DialogResult = DialogResult.OK;
                    }
                    catch (Exception ex)
                    {
                        failure = ex;
                        dialog.DialogResult = DialogResult.Cancel;
                    }
                };
                dialog.FormClosing += (sender, e) => {
                    if (client.IsBusy) { e.Cancel = true; client.CancelAsync(); }
                };
                if (dialog.ShowDialog() != DialogResult.OK)
                {
                    if (failure != null && !(failure is OperationCanceledException)) throw failure;
                    return false;
                }
            }
            Process.Start(new ProcessStartInfo(installer, "/NOCLOSEAPPLICATIONS /NORESTART") { UseShellExecute = true });
            launched = true;
            return true;
        }
        finally
        {
            if (!launched)
            {
                File.Delete(installer);
                Directory.Delete(folder);
            }
        }
    }
}
