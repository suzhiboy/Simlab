using Godot;
using Godot.Collections;
using System.Text;

// The native node remains scene-owned. All calls originate on the Godot main thread.
public partial class SimulationSession : RefCounted
{
    private static readonly StringName StartCommand = new("start_firmware");
    private static readonly StringName StopCommand = new("stop_firmware");
    private static readonly StringName SnapshotCommand = new("get_peripherals");
    private static readonly string[] Display = BuildDisplay();
    private Node _mcu = null!;

    // Match the GDScript session contract exactly, including case.
    private Dictionary _debug = new();

    public void bind_mcu(Node node)
    {
        _mcu = node;
        bool control = node.HasSignal("debug_state") && node.HasMethod("debug_enable")
            && node.HasMethod("debug_pause") && node.HasMethod("debug_continue");
        _debug = new Dictionary
        {
            ["control"] = control,
            ["breakpoints"] = control && node.HasMethod("debug_set_breakpoints"),
            ["instruction"] = control && node.HasMethod("debug_step_instruction"),
            ["source"] = control && node.HasMethod("debug_step_source"),
            ["memory"] = control && node.HasMethod("debug_read_memory") && node.HasSignal("debug_memory")
        };
    }

    public Dictionary debug_capabilities() => _debug.Duplicate();
    private bool Supports(string feature) => _debug.ContainsKey(feature) && _debug[feature].AsBool();

    private enum Phase { Ready, Loading, Running, Paused, Stopped, Failed }
    private Phase _phase;
    private bool _booted;
    private bool _attached;
    private bool _pending;
    private string _error = "";

    public string runtime_directory() => System.Runtime.InteropServices.RuntimeEnvironment.GetRuntimeDirectory();
    public string phase() => _phase.ToString().ToLowerInvariant();
    public bool is_active() => _phase is Phase.Loading or Phase.Running or Phase.Paused;
    public bool is_paused() => _phase == Phase.Paused;
    public bool has_booted() => _booted;
    public bool debug_attached() => _attached;
    public bool command_pending() => _pending;
    public string last_error() => _error;

    public void reset_selection()
    {
        if (is_active()) return;
        _phase = Phase.Ready;
        _booted = _pending = false;
        _error = "";
    }

    public bool start_firmware(string path)
    {
        if (is_active()) return false;
        reset_selection();
        // The bridge may emit simulation_error synchronously inside Call.
        _phase = Phase.Loading;
        if (_mcu.Call(StartCommand, path).AsBool()) return true;
        if (_phase == Phase.Loading) fail_session("Firmware start rejected");
        return false;
    }

    public void confirm_boot()
    {
        if (_phase != Phase.Loading) return;
        _phase = Phase.Running;
        _booted = true;
    }

    public void stop_firmware()
    {
        if (!is_active()) return;
        _phase = Phase.Stopped;
        _pending = false;
        _mcu.Call(StopCommand);
    }

    public void fail_session(string message)
    {
        stop_firmware();
        _phase = Phase.Failed;
        _error = message;
    }

    public bool debug_enable(bool enabled)
    {
        if (!Supports("control")) return false;
        if (_attached == enabled) return true;
        if (!_mcu.Call("debug_enable", enabled).AsBool()) return false;
        _attached = enabled;
        _pending = is_active();
        return true;
    }

    // A queued command does not change the displayed CPU state until acknowledged.
    public void confirm_debug(Dictionary state)
    {
        if (_phase is not (Phase.Running or Phase.Paused)) return;
        _pending = false;
        _phase = state["paused"].AsBool() ? Phase.Paused : Phase.Running;
    }

    public bool debug_command(StringName command, long[] targets)
    {
        if (!_attached || _pending) return false;
        bool accepted = command.ToString() switch
        {
            "debug_pause" when _phase == Phase.Running => _mcu.Call(command).AsBool(),
            "debug_continue" when is_paused() => _mcu.Call(command).AsBool(),
            "debug_step_instruction" when is_paused() && Supports("instruction") => _mcu.Call(command).AsBool(),
            "debug_step_source" when is_paused() && Supports("source") && targets.Length > 0 =>
                _mcu.Call(command, targets).AsBool(),
            _ => false
        };
        _pending = accepted;
        return accepted;
    }

    public bool set_breakpoints(long[] points) =>
        Supports("breakpoints") && points.Length <= 128 && _mcu.Call("debug_set_breakpoints", points).AsBool();

    public bool read_memory(long address, int length, long id) =>
        Supports("memory") && _attached && is_paused() && !_pending &&
        _mcu.Call("debug_read_memory", address, length, id).AsBool();

    public Dictionary get_peripherals() => _mcu.Call(SnapshotCommand).AsGodotDictionary();

    public bool send_uart(byte[] bytes) =>
        _phase == Phase.Running && !_pending && bytes.Length is > 0 and <= 4096 &&
        _mcu.Call("send_uart", bytes).AsBool();

    public Dictionary pwm_metrics(Dictionary registers, int timer, int channel) =>
        PwmMetrics.Calculate(registers, timer, channel);

    public string decode_uart(byte[] bytes)
    {
        var text = new StringBuilder(bytes.Length);
        foreach (byte value in bytes)
            text.Append(Display[value]);
        return text.ToString();
    }

    private static string[] BuildDisplay()
    {
        var table = new string[256];
        for (int i = 0; i < table.Length; ++i)
            table[i] = i switch
            {
                13 => "",
                9 or 10 or >= 32 and <= 126 => ((char)i).ToString(),
                _ => $"\\x{i:X2}"
            };
        return table;
    }
}
