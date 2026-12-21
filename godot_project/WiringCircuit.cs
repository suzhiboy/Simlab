using Godot;
using SimLab.Circuits;
using System.Linq;
using System;
using System.Collections.Generic;

public partial class WiringCircuit : RefCounted
{
    private readonly Dictionary<int, Part> _owners = new();
    private CircuitTopology graph = new();
    private readonly int[] _levels = new int[48];
    private int[] _pads = Array.Empty<int>();
    private int _origin = -1;
    private bool _powered;

    private record Part(int FirstTerminal, int TerminalCount, string Behavior);

    public void register_part(int first, int count, string behavior, int componentId)
    {
        graph.Register(new Component(componentId,behavior,first,count));
        var part = new Part(first, count, behavior);
        for (int i = 0; i < count; ++i) _owners.Add(first+i, part);
    }

    public void remove_part(int first)
    {
        if (!_owners.TryGetValue(first, out var part)) return;
        for (int i = 0; i < part.TerminalCount; ++i)
        {
            int id = part.FirstTerminal+i;
            if (_origin == id) cancel_drag();
            graph.Remove(id);
            _owners.Remove(id);
        }
    }

    public void configure(int[] pads)
    {
        _pads = pads;
        _owners.Clear();
        graph = new CircuitTopology();
        graph.Register(new Component(0,"board",0,pads.Length),pads);
        cancel_drag();
        power(false);
    }

    public void power(bool enabled)
    {
        _powered = enabled;
        Array.Fill(_levels, -1);
    }

    public void drive(int pin, int level)
    {
        if (_powered && (uint)pin < _levels.Length) _levels[pin] = level;
    }

    public bool plan_mounts(int[] rows,bool commit) => graph.PlanMounts(rows,commit);
    public bool mount(int first,int[] holes) => graph.PlanMounts(new[]{first,holes.Length}.Concat(holes).ToArray(),true);
    public void lock_graph(bool locked) => graph.Locked = locked;
    public int rail_split(int columns) => CircuitTopology.RailSplit(columns);
    public int breadboard_strip(int offset,int count) => CircuitTopology.Strip(offset,count);
    public int[] short_path() => graph.ShortPath(37,38);
    public int net_id(int t) => graph.Network(t).Id;
    public int[] members(int t) => graph.Network(t).Members;
    public int[] edges() => graph.Wires.Values.SelectMany(w=>new[]{w.Id,w.A,w.B}).ToArray();
    public string connect_wire(int a,int b,int id) => graph.Connect(a,b,id,false);
    public string reconnect(int id,int a,int b) => graph.Connect(a,b,id,true);
    public void cut(int id) { if (!graph.Locked) graph.Delete(id); }
    public void external(int id,int mask) => graph.External(id,mask);
    public int source(int terminal)
    {
        if (!graph.Terminals.ContainsKey(terminal)) return -1;
        foreach (var w in graph.Wires.Values)
        {
            if (w.A==terminal && w.B<_pads.Length) return w.B;
            if (w.B==terminal && w.A<_pads.Length) return w.A;
        }
        return graph.Network(terminal).Members.FirstOrDefault(t=>t<_pads.Length,-1);
    }
    public int level(int terminal) => !_powered || !graph.Terminals.ContainsKey(terminal) ? -1 :
        (int)graph.Resolve(terminal,_levels);

    public int output(int terminal)
    {
        if (!_owners.TryGetValue(terminal, out var part)) return -1;
        int start = part.FirstTerminal;
        return part.Behavior switch
        {
            "led" => level(start) == 1 && level(start+1) == 0 ? 1 : 0,
            "probe" => level(start),
            _ => -1
        };
    }
    public void unplug(int terminal) { if (!graph.Locked) graph.Unplug(terminal); }
    public void clear_links() { cancel_drag(); if (!graph.Locked) graph.Clear(); }
    public int origin() => _origin;
    public void cancel_drag() => _origin = -1;
    public bool begin_drag(int id)
    {
        cancel_drag();
        if (!_owners.ContainsKey(id) && (uint)id >= _pads.Length) return false;
        _origin = id;
        return true;
    }

    public int pick_terminal(Vector2[] points, Vector2 cursor)
    {
        float best = 15 * 15;
        int hit = -1;
        for (int i = 0; i < points.Length; ++i)
        {
            float distance = points[i].DistanceSquaredTo(cursor);
            if (distance >= best) continue;
            best = distance;
            hit = i;
        }
        return hit;
    }

    // Sample a cubic with upright strain relief at both sockets.
    public Vector3[] wire_path(Vector3 a, Vector3 b, float lift)
    {
        var path = new Vector3[25];
        Vector3 rise = Vector3.Up * lift;
        for (int i = 0; i < path.Length; ++i)
            path[i] = a.BezierInterpolate(a + rise, b + rise, b, i / 24f);
        return path;
    }

    public string check_target(int id)
    {
        if (graph.Locked) return "locked";
        if (_origin < 0 || id < 0) return "cancel";
        int terminal = Math.Max(_origin, id), pad = Math.Min(_origin, id);
        if (pad>=_pads.Length) return graph.Validate(terminal,pad);
        if (!_owners.TryGetValue(terminal, out var part))
            return "pair";
        if (graph.Validate(terminal,pad)=="occupied") return "occupied";
        int pin = _pads[pad];
        if (pin != -2 && pin != -3 && (uint)pin >= _levels.Length) return "unsupported";
        if (part.Behavior == "contact" && (terminal == part.FirstTerminal) != (pin < 0)) return "rail";
        if (part.Behavior == "level" && pin < 0) return "rail";
        if (graph.Wires.Values.Any(w=>(w.A==pad && w.B==terminal)||(w.B==pad && w.A==terminal))) return "duplicate";
        if (part.Behavior is "junction" or "breadboard") return "ok";
        for (int i = 0; i < part.TerminalCount; i++)
        {
            int peer = part.FirstTerminal + i;
            int other = source(peer);
            if (peer != terminal && other >= 0 && _pads[other] == pin)
                return "same";
        }
        return "ok";
    }

    public string drop_on(int id)
    {
        string result = check_target(id);
        if (result == "ok")
        {
            int t=Math.Max(id,_origin);
            if (Math.Min(id,_origin)<_pads.Length && _owners[t].Behavior!="junction")
            {
                var prior=graph.Wires.Values.FirstOrDefault(w=>(w.A==t && w.B<_pads.Length)||(w.B==t && w.A<_pads.Length));
                if (prior!=null) { int pad=Math.Min(id,_origin); cancel_drag(); return reconnect(prior.Id,pad,t); }
            }
            result=connect_wire(_origin,id,0);
        }
        cancel_drag();
        return result;
    }
}
