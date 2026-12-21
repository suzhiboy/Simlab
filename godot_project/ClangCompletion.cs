using Godot;
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Text;
using System.Text.Json;
using System.Text.RegularExpressions;
using System.Threading;
using System.Threading.Tasks;
using File = System.IO.File;

public partial class ClangCompletion : RefCounted
{
    private string _exe = "";
    private CancellationTokenSource? _stop;
    private Task<string[]>? _pending;
    private readonly SemaphoreSlim _serial = new(1);
    private readonly object _gate = new();
    private Process? _process;
    private string _python = "";
    private string _directory = "";
    private string[] _units = Array.Empty<string>();
    private bool _indexed;
    public int server_pid()
    {
        lock (_gate) return _process?.Id ?? 0;
    }

    public bool disconnected()
    {
        lock (_gate) return _process?.HasExited == true;
    }

    private string _file = "";
    private int _version;
    private static readonly Regex Word = new(@"^[A-Za-z_]\w*$");

    public bool configure(string root, string python = "")
    {
        stop();
        _python = python;
        _exe = "";
        if (!Directory.Exists(root)) return false;
        var cache = Path.Combine(root, ".build-local", "out", "CMakeCache.txt");
        if (File.Exists(cache))
        {
            var entry = File.ReadLines(cache).FirstOrDefault(x => x.StartsWith("ARM_GCC:FILEPATH="));
            if (entry != null && Path.IsPathFullyQualified(entry.Split('=',2)[1]))
                _exe = Path.Combine(Path.GetDirectoryName(entry.Split('=',2)[1]) ?? "", "clangd.exe");
        }
        if (!File.Exists(_exe))
            _exe = (System.Environment.GetEnvironmentVariable("PATH") ?? "").Split(Path.PathSeparator)
                .Where(Path.IsPathFullyQualified).Select(p => Path.Combine(p,"clangd.exe")).FirstOrDefault(File.Exists) ?? "";
        return _exe != "";
    }

    public string executable_path() => _exe;
    public bool busy() => _pending != null;
    public bool ready() => _pending?.IsCompleted == true;
    public string[] take()
    {
        var result = _pending;
        _pending = null;
        return result?.IsCompletedSuccessfully == true ? result.Result : Array.Empty<string>();
    }

    public void stop()
    {
        _stop?.Cancel();
        _stop?.Dispose();
        _stop = null;
        _pending = null;
        lock (_gate) Close();
    }

    private void Close()
    {
        try { if (_process is { HasExited:false }) _process.Kill(); }
        catch (Exception ex) when (ex is InvalidOperationException or System.ComponentModel.Win32Exception) { }
        _process?.Dispose();
        _process = null;
        if (_directory != "")
        {
            try
            {
                File.Delete(Path.Combine(_directory, "compile_commands.json"));
                Directory.Delete(_directory);
            }
            catch (Exception ex) when (ex is IOException or UnauthorizedAccessException) { }
            _directory = "";
        }
    }

    public void request(string path, string target, string root, string text, int line, string prefix, bool inspect = false, string navigation = "")
    {
        if (_exe == "" || busy()) return;
        _stop ??= new();
        var token = _stop.Token;
        _pending = Task.Run(async () =>
        {
            await _serial.WaitAsync(token).ConfigureAwait(false);
            try
            {
                using var timeout = CancellationTokenSource.CreateLinkedTokenSource(token);
                timeout.CancelAfter(5000);
                return await Query(path,target,root,text,line,prefix,inspect,navigation,timeout.Token);
            }
            catch (Exception)
            {
                lock (_gate) Close();
                return new[] { "!offline" };
            }
            finally { _serial.Release(); }
        },token);
    }

    private string Commands(string target, string root)
    {
        var args = new[] { Path.Combine(root, "tools", "compile_lab.py"), "--compile-commands", target };
        var result = BuildProcess.Run(_python, args, 4000, 16 * 1024 * 1024);
        if (result[0] != "0") throw new InvalidDataException();
        using var db = JsonDocument.Parse(result[1]);
        _units = db.RootElement.EnumerateArray().Select(entry => entry.GetProperty("file").GetString()!).ToArray();
        return result[1];
    }

    private string[] Locations(JsonElement result, string path, string text)
    {
        if (result.ValueKind == JsonValueKind.Null) return Array.Empty<string>();
        var matches = new List<string>();
        var sources = new Dictionary<string,string[]>(StringComparer.OrdinalIgnoreCase)
            { [Path.GetFullPath(path)] = text.Split('\n') };
        foreach (var item in result.EnumerateArray())
        {
            var uri = new Uri(item.GetProperty("uri").GetString()!);
            if (!uri.IsFile || !_units.Contains(uri.LocalPath, StringComparer.OrdinalIgnoreCase)) continue;
            string file = uri.LocalPath;
            if (!sources.TryGetValue(file, out var lines))
            {
                if (new FileInfo(file).Length > 1048576) continue;
                sources[file] = lines = File.ReadAllLines(file);
            }
            var start = item.GetProperty("range").GetProperty("start");
            int row = start.GetProperty("line").GetInt32();
            if (row < 0 || row >= lines.Length) continue;
            int offset = Math.Clamp(start.GetProperty("character").GetInt32(), 0, lines[row].Length);
            int column = lines[row][..offset].EnumerateRunes().Count();
            matches.Add(JsonSerializer.Serialize(new { file, row, column }));
        }
        return matches.Distinct().ToArray();
    }

    private async Task<string[]> Query(string path,string target,string root,string text,int line,string prefix,bool inspect,string navigation,CancellationToken token)
    {
        // clangd uses UTF-16 positions. The prefix is the current line up to the caret.
        var uri = new Uri(path).AbsoluteUri;
        Process server;
        bool start;
        lock (_gate)
        {
            if (_process?.HasExited == true) throw new IOException();
            start = _process == null || _file != path;
        }
        // Never wait for Python while holding the UI lifecycle lock.
        var commands = start ? Commands(target, root) : "";
        lock (_gate)
        {
            token.ThrowIfCancellationRequested();
            if (start)
            {
                Close();
                var data = System.Environment.GetEnvironmentVariable("SIMLAB_DATA_DIR");
                var cacheRoot = string.IsNullOrEmpty(data) ? Path.Combine(root, ".build-local") : data;
                _directory = Directory.CreateDirectory(Path.Combine(cacheRoot,"clangd",Guid.NewGuid().ToString("N"))).FullName;
                File.WriteAllText(Path.Combine(_directory, "compile_commands.json"), commands);
                _indexed = false;
                var info = new ProcessStartInfo(_exe) {
                    UseShellExecute=false, RedirectStandardInput=true, RedirectStandardOutput=true,
                    RedirectStandardError=true, CreateNoWindow=true, WorkingDirectory=Path.GetDirectoryName(_directory)!
                };
                foreach (var arg in new[] {"--enable-config=false","--background-index=false","--header-insertion=never",
                    "--log=error","--compile-commands-dir="+_directory,"--sync"}) info.ArgumentList.Add(arg);
                _process = Process.Start(info)!;
                _process.BeginErrorReadLine();
                _file = path;
                _version = 0;
            }
            server = _process!;
        }
        Stream input = server.StandardInput.BaseStream, output = server.StandardOutput.BaseStream;
        async Task Send(object message)
        {
            var bytes = JsonSerializer.SerializeToUtf8Bytes(message);
            await input.WriteAsync(Encoding.ASCII.GetBytes($"Content-Length: {bytes.Length}\r\n\r\n"),token);
            await input.WriteAsync(bytes,token);
            await input.FlushAsync(token);
        }
        int version = ++_version;
        var issues = new List<string>();
        var rows = inspect ? text.Split('\n') : Array.Empty<string>();
        async Task<JsonDocument> Receive(int id)
        {
            var header = new byte[4096];
            while (true)
            {
                int n = 0;
                do
                {
                    await output.ReadExactlyAsync(header.AsMemory(n,1),token);
                    n++;
                } while (n < 4 || !header.AsSpan(n-4,4).SequenceEqual("\r\n\r\n"u8));
                int size = int.Parse(Regex.Match(Encoding.ASCII.GetString(header,0,n),@"Content-Length:\s*(\d+)").Groups[1].Value);
                if (size > 8388608) throw new InvalidDataException();
                var bytes = new byte[size];
                await output.ReadExactlyAsync(bytes,token);
                var doc = JsonDocument.Parse(bytes);
                if (doc.RootElement.TryGetProperty("id",out var number) && number.GetInt32()==id) return doc;
                using (doc)
                {
                    var message = doc.RootElement;
                    if (!inspect || !message.TryGetProperty("method",out var method) ||
                        method.GetString()!="textDocument/publishDiagnostics") continue;
                    var data = message.GetProperty("params");
                    if (new Uri(data.GetProperty("uri").GetString()!) != new Uri(uri) ||
                        !data.TryGetProperty("version",out var rev) || rev.GetInt32()!=version) continue;
                    issues.Clear();
                    foreach (var diagnostic in data.GetProperty("diagnostics").EnumerateArray().Take(50))
                    {
                        var position = diagnostic.GetProperty("range").GetProperty("start");
                        var row = position.GetProperty("line").GetInt32()+1;
                        if (row < 1 || row > rows.Length) continue;
                        int offset = Math.Clamp(position.GetProperty("character").GetInt32(), 0, rows[row-1].Length);
                        // CodeEdit counts Unicode scalars, LSP positions count UTF-16 code units.
                        int column = rows[row-1][..offset].EnumerateRunes().Count() + 1;
                        int severity = diagnostic.TryGetProperty("severity", out var level)
                            ? level.GetInt32() switch { 1 => 0, 2 => 1, _ => 2 } : 2;
                        string messageText = diagnostic.GetProperty("message").GetString() ?? "";
                        issues.Add(JsonSerializer.Serialize(new { row, column, severity, version, messageText }));
                    }
                }
            }
        }
        const string jsonrpc = "2.0";
        if (start)
        {
            await Send(new {jsonrpc,id=0,method="initialize",@params=new {processId=System.Environment.ProcessId,
                rootUri=new Uri(Path.GetDirectoryName(path)!+Path.DirectorySeparatorChar).AbsoluteUri,
                capabilities=new {textDocument=new {publishDiagnostics=new {versionSupport=true}, hover=new {contentFormat=new[]{"plaintext"}}}}}});
            using var init = await Receive(0);
            await Send(new {jsonrpc,method="initialized",@params=new {}});
            await Send(new {jsonrpc,method="textDocument/didOpen",@params=new {textDocument=new {uri,languageId="c",version,text}}});
        }
        else
            await Send(new {jsonrpc,method="textDocument/didChange",@params=new {textDocument=new {uri,version},contentChanges=new[] {new {text}}}});
        // Open sibling translation units on demand. With --sync their dynamic
        // index is ready before the navigation request, without a disk index.
        if (navigation != "" && !_indexed)
        {
            int barrier = 0;
            foreach (var unit in _units)
            {
                if (new Uri(unit) == new Uri(uri)) continue;
                if (new FileInfo(unit).Length > 1048576) throw new InvalidDataException();
                var source = await File.ReadAllTextAsync(unit, token);
                await Send(new {jsonrpc,method="textDocument/didOpen",@params=new {
                    textDocument=new {uri=new Uri(unit).AbsoluteUri,languageId="c",version=1,text=source}}});
                // Drain notifications before writing another large document.
                await Send(new {jsonrpc,id=--barrier,method="textDocument/documentSymbol",
                    @params=new {textDocument=new {uri=new Uri(unit).AbsoluteUri}}});
                using var drained = await Receive(barrier);
            }
            _indexed = true;
        }
        var method = navigation == "" ? (inspect ? "hover" : "completion") : navigation;
        var document = new {uri};
        var position = new {line,character=prefix.Length};
        object parameters = method == "references"
            ? new {textDocument=document,position,context=new {includeDeclaration=true}}
            : new {textDocument=document,position};
        await Send(new {jsonrpc,id=version,method="textDocument/"+method,@params=parameters});
        using var reply = await Receive(version);
        var result = reply.RootElement.GetProperty("result");
        if (navigation != "") return Locations(result, path, text);
        if (inspect)
        {
            string hint = "";
            if (result.ValueKind==JsonValueKind.Object && result.TryGetProperty("contents",out var contents))
                hint = contents.ValueKind==JsonValueKind.String ? contents.GetString()! :
                    contents.TryGetProperty("value",out var value) ? value.GetString()! : "";
            issues.Insert(0,hint);
            return issues.ToArray();
        }
        if (result.ValueKind == JsonValueKind.Null) return Array.Empty<string>();
        var items = result.ValueKind == JsonValueKind.Array ? result : result.GetProperty("items");
        return items.EnumerateArray().Select(item => item.TryGetProperty("filterText", out var word)
            ? word.GetString()! : item.GetProperty("label").GetString()!.Trim())
            .Where(w => Word.IsMatch(w)).Distinct().Take(80).ToArray();
    }
}
