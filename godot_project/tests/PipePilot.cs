using Godot;
using System;
using System.Diagnostics;
using System.IO;
using System.IO.Pipes;
using System.Threading;
using System.Threading.Tasks;

// Test-only, single-use protocol. Only the controller runs off the scene thread.
public partial class PipePilot : RefCounted
{
    private NamedPipeClientStream? _client;

    public int receive(string name)
    {
        _client = new NamedPipeClientStream(".", name, PipeDirection.InOut, PipeOptions.CurrentUserOnly);
        _client.Connect(5000);
        return _client.ReadByte();
    }

    public int ready()
    {
        _client!.WriteByte(42);
        return _client.ReadByte();
    }

    public void report(int value)
    {
        _client!.WriteByte((byte)value);
        _client.Dispose();
    }

    public string probe(string engine, string project, int mode)
    {
        try
        {
            return Run(engine, project, mode).GetAwaiter().GetResult();
        }
        catch (Exception ex)
        {
            return ex.ToString();
        }
    }

    private static async Task<string> Run(string engine, string project, int mode)
    {
        var name = "simlab-" + Guid.NewGuid().ToString("N");
        using var server = new NamedPipeServerStream(name, PipeDirection.InOut, 1,
            PipeTransmissionMode.Byte, PipeOptions.Asynchronous | PipeOptions.CurrentUserOnly);
        var start = new ProcessStartInfo(engine) { CreateNoWindow = true, UseShellExecute = false, RedirectStandardError = true };
        foreach (var arg in new[] { "--headless", "--path", project, "--script", "res://tests/PipeWorker.gd", "--", name })
            start.ArgumentList.Add(arg);
        using var deadline = new CancellationTokenSource(8000);
        var clock = Stopwatch.StartNew();
        using var child = Process.Start(start) ?? throw new InvalidOperationException();
        var errors = child.StandardError.ReadToEndAsync();
        try
        {
            await server.WaitForConnectionAsync(deadline.Token).ConfigureAwait(false);
            await server.WriteAsync(new byte[] { (byte)mode }, deadline.Token).ConfigureAwait(false);
            var reply = new byte[1];
            if (await server.ReadAsync(reply.AsMemory(), deadline.Token).ConfigureAwait(false) != 1 || reply[0] != 42)
                return "worker failed before boot";
            var peak = child.PeakWorkingSet64;
            var elapsed = clock.ElapsedMilliseconds;
            if (mode == 1) child.Kill();
            if (mode == 0 || mode == 3) server.WriteByte(1);
            using var response = new CancellationTokenSource(mode == 2 ? 600 : 5000);
            try
            {
                var length = await server.ReadAsync(reply.AsMemory(), response.Token).ConfigureAwait(false);
                if (length == 0)
                {
                    await child.WaitForExitAsync(deadline.Token).ConfigureAwait(false);
                    return child.ExitCode != 0 ? "crash" : "unexpected EOF";
                }
                await child.WaitForExitAsync(deadline.Token).ConfigureAwait(false);
                if (reply[0] != 1 || child.ExitCode != 0) return "invalid simulation result";
                var diagnostics = await errors.ConfigureAwait(false);
                if (diagnostics.Contains("ERROR:")) return diagnostics;
                GD.Print($"Pipe worker elapsed_ms={elapsed} peak_bytes={peak}");
                return "ok";
            }
            catch (IOException) when (mode == 1 && child.WaitForExit(2000) && child.ExitCode != 0)
            {
                return "crash";
            }
            catch (OperationCanceledException) when (response.IsCancellationRequested)
            {
                return "timeout";
            }
        }
        catch (OperationCanceledException)
        {
            if (!child.HasExited) child.Kill();
            return $"Worker deadline exceeded (connected={server.IsConnected}) " + await errors.ConfigureAwait(false);
        }
        finally
        {
            if (!child.HasExited) child.Kill(true);
            if (!child.WaitForExit(2000)) throw new TimeoutException("Worker did not exit");
        }
    }
}
