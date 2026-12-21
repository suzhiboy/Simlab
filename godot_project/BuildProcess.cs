using Godot;
using Microsoft.Win32.SafeHandles;
using System;
using System.ComponentModel;
using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading.Tasks;

public partial class BuildProcess : RefCounted
{
    // Python waits for admission before loading the driver or spawning tools.
    private const string Gate = "import sys,runpy\nif sys.stdin.readline()!='go\\n': sys.exit(1)\nsys.argv.pop(0)\nrunpy.run_path(sys.argv[0],run_name='__main__')";
    private const uint ActiveProcess = 8, JobMemory = 0x200, KillOnClose = 0x2000;

    [StructLayout(LayoutKind.Sequential)]
    private struct Limits
    {
        public long ProcessTime, JobTime;
        public uint Flags;
        public nuint Minimum, Maximum;
        public uint Processes;
        public nuint Affinity;
        public uint Priority, Scheduling;
        public ulong Reads, Writes, Other, ReadBytes, WriteBytes, OtherBytes;
        public nuint ProcessBytes, JobBytes, PeakProcess, PeakJob;
    }

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern SafeFileHandle CreateJobObjectW(IntPtr attributes, IntPtr name);
    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool SetInformationJobObject(SafeFileHandle job, int info, ref Limits limits, int length);
    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool AssignProcessToJobObject(SafeFileHandle job, SafeProcessHandle process);

    private static SafeFileHandle CreateJob()
    {
        var job = CreateJobObjectW(IntPtr.Zero, IntPtr.Zero);
        var limits = new Limits { Flags = ActiveProcess | JobMemory | KillOnClose, Processes = 16, JobBytes = 1024u * 1024 * 1024 };
        if (!job.IsInvalid && SetInformationJobObject(job, 9, ref limits, Marshal.SizeOf<Limits>()))
            return job;
        var error = new Win32Exception();
        job.Dispose();
        throw error;
    }

    private static async Task<string> Drain(StreamReader reader, int limit = 256 * 1024)
    {
        var text = new StringBuilder();
        var buffer = new char[4096];
        int count;
        while ((count = await reader.ReadAsync(buffer.AsMemory()).ConfigureAwait(false)) > 0)
            text.Append(buffer, 0, Math.Min(count, limit - text.Length));
        return text.ToString();
    }

    public string[] compile(string python, string[] args, int timeoutMs) => Run(python, args, timeoutMs);

    internal static string[] Run(string python, string[] args, int timeoutMs, int outputLimit = 256 * 1024)
    {
        try
        {
            using var job = OperatingSystem.IsWindows() ? CreateJob() : null;
            var start = new ProcessStartInfo(python)
            {
                UseShellExecute = false, CreateNoWindow = true, RedirectStandardInput = true,
                RedirectStandardOutput = true, RedirectStandardError = true,
                StandardOutputEncoding = Encoding.UTF8, StandardErrorEncoding = Encoding.UTF8
            };
            foreach (var arg in new[] { "-I", "-X", "utf8", "-c", Gate }) start.ArgumentList.Add(arg);
            foreach (var arg in args) start.ArgumentList.Add(arg);
            using var child = Process.Start(start) ?? throw new InvalidOperationException();
            var admitted = false;
            try
            {
                if (job != null && !AssignProcessToJobObject(job, child.SafeHandle))
                    throw new Win32Exception();
                admitted = job != null;
                var output = Drain(child.StandardOutput, outputLimit);
                var errors = Drain(child.StandardError);
                child.StandardInput.WriteLine("go");
                child.StandardInput.Close();
                if (!child.WaitForExit(timeoutMs))
                    return new[] { "-1", "编译超时，已停止编译进程。请检查工具链后重试。" };
                // Descendants may still own the output handles when Python exits.
                job?.Dispose();
                if (!Task.WaitAll(new Task[] { output, errors }, 2000))
                    return new[] { "-1", "编译输出读取超时。" };
                var result = output.GetAwaiter().GetResult();
                return new[] { child.ExitCode.ToString(), result.Length == 0 ? errors.GetAwaiter().GetResult() : result };
            }
            finally
            {
                job?.Dispose();
                if (!admitted && !child.HasExited) child.Kill(true);
            }
        }
        catch (Exception ex) when (ex is Win32Exception or IOException or InvalidOperationException or AggregateException)
        {
            return new[] { "-1", "无法运行受限编译进程。" + ex.Message };
        }
    }
}
