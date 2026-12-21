using System;
using System.Collections.Generic;
using System.Linq;

namespace SimLab.Circuits;

public sealed record Component(int Id, string Behavior, int First, int Count);
public sealed record Terminal(int Id, Component Owner, int Pin);
public sealed record Wire(int Id, int A, int B);
public enum Signal { Conflict = -2, Floating = -1, Low, High }
public sealed record Net(int Id, int[] Members, int[] Pins);

// Extension boundary for devices that need more than a digital logic level.
public interface INetworkDevice
{
    void Sample(IReadOnlyList<Net> connections, long timeUs);
}

// No Godot dependencies. Rebuild connected components lazily after graph edits.
// GPIO transitions only replace one source value and never traverse edges.
public sealed class CircuitTopology
{
    public readonly Dictionary<int, Terminal> Terminals = new();
    public readonly SortedDictionary<int, Wire> Wires = new();
    private readonly Dictionary<int, Net> _nets = new();
    private readonly Dictionary<int, int> _external = new();
    private Dictionary<int,int> _contacts = new();

    // Physical contacts survive clearing or replacing jumper wires.
    // Packed rows: first terminal, number of pins, destination holes.
    // Release the moving group in a scratch copy so a failed drop is atomic.
    public bool PlanMounts(int[] rows, bool commit)
    {
        if (Locked) return false;
        if (rows.Length==0) return true;
        var contacts = new Dictionary<int,int>(_contacts);
        var moving = new HashSet<int>();
        for (int i=0;i<rows.Length;)
        {
            if (rows.Length-i<2 || !Terminals.TryGetValue(rows[i++],out var pin) ||
                pin.Owner.First!=pin.Id || pin.Owner.Behavior=="breadboard" ||
                !moving.Add(pin.Id)) return false;
            int n=rows[i++];
            if ((n!=0 && n!=pin.Owner.Count) || n>rows.Length-i) return false;
            for (int j=0;j<pin.Owner.Count;j++) contacts.Remove(pin.Id+j);
            i+=n;
        }
        var occupied = contacts.Values.ToHashSet();
        foreach (var edge in Wires.Values)
        {
            occupied.Add(edge.A);
            occupied.Add(edge.B);
        }
        for (int i=0;i<rows.Length;)
        {
            int first=rows[i++], count=rows[i++];
            var strips=new HashSet<int>();
            int board=-1;
            for (int j=0;j<count;j++)
            {
                int hole=rows[i++];
                if (!Terminals.TryGetValue(hole,out var socket) || socket.Owner.Behavior!="breadboard" ||
                    !occupied.Add(hole) || (board>=0 && board!=socket.Owner.First)) return false;
                board=socket.Owner.First;
                if (!strips.Add(Strip(hole-board,socket.Owner.Count))) return false;
                contacts[first+j]=hole;
            }
        }
        if (commit)
        {
            _contacts=contacts;
            _dirty=true;
        }
        return true;
    }

    private bool _dirty = true;
    private int _next = 1;
    public bool Locked { get; set; }

    public void Register(Component part, int[]? pins = null)
    {
        for (int i=0; i<part.Count; i++)
        {
            int id = part.First+i;
            Terminals.Add(id, new Terminal(id, part, pins?[i] ?? -4));
        }
        _dirty = true;
    }

    public void Remove(int terminal)
    {
        Unplug(terminal);
        _contacts.Remove(terminal);
        foreach (var c in _contacts.Where(c=>c.Value==terminal).ToArray()) _contacts.Remove(c.Key);
        Terminals.Remove(terminal);
        _external.Remove(terminal);
        _dirty = true;
    }

    public void Clear() { Wires.Clear(); _dirty = true; }
    public void Unplug(int terminal)
    {
        foreach (var edge in Wires.Values.Where(w => w.A==terminal || w.B==terminal).ToArray())
            Delete(edge.Id);
    }
    public void Delete(int id) { if (Wires.Remove(id)) _dirty = true; }

    // Each column has two five-hole strips. Full boards split both rails after column 32.
    public static int RailSplit(int columns) => columns==63 ? 32 : 0;
    public static int Strip(int offset, int count)
    {
        int columns=count/12;
        if (offset<columns*10) return offset/5;
        int rail=offset/columns-10;
        return columns*2+rail+(RailSplit(columns)>0 && offset%columns>=RailSplit(columns) ? 2 : 0);
    }

    public string Validate(int a, int b, int replace = 0)
    {
        if (Locked) return "locked";
        if (a==b || !Terminals.TryGetValue(a,out var x) || !Terminals.TryGetValue(b,out var y)) return "pair";
        if (_contacts.ContainsValue(a) || _contacts.ContainsValue(b)) return "occupied";
        if (x.Pin == -1 || y.Pin == -1) return "unsupported";
        if (x.Owner == y.Owner && x.Owner.Id != 0 &&
            (x.Owner.Behavior!="breadboard" || Strip(a-x.Owner.First,x.Owner.Count)==Strip(b-y.Owner.First,y.Owner.Count))) return "pair";
        if (Wires.Values.Any(w => w.Id!=replace && ((w.A==a && w.B==b)||(w.A==b && w.B==a)))) return "duplicate";
        foreach (var (socket, pad) in new[] {(x,y),(y,x)})
        {
            if (pad.Pin == -4) continue;
            if (socket.Owner.Behavior == "contact" && (socket.Id==socket.Owner.First)!=(pad.Pin<0)) return "rail";
            if (socket.Owner.Behavior == "level" && pad.Pin<0) return "rail";
        }
        return "ok";
    }

    public string Connect(int a, int b, int id, bool replace)
    {
        if (id<0 || (replace && !Wires.ContainsKey(id)) || (!replace && Wires.ContainsKey(id))) return "pair";
        var result = Validate(a,b,id);
        if (result!="ok") return result;
        if (id==0) id=_next;
        Wires[id]=new Wire(id,a,b);
        _next=Math.Max(_next,id+1);
        _dirty=true;
        return "ok";
    }

    // Follow the shortest chain of jumpers between power and ground. Collapse
    // conductive strips and plugged pins, keeping wire IDs for the inspector.
    public int[] ShortPath(int source, int ground)
    {
        int Key(int t)
        {
            if (_contacts.TryGetValue(t,out int hole) && Terminals[t].Pin!=-1) t=hole;
            var owner=Terminals[t].Owner;
            if (owner.Behavior!="breadboard") return t;
            int col=owner.Count/12, offset=t-owner.First;
            if (offset<10*col) return owner.First+offset/5*5;
            int split=RailSplit(col);
            return t-offset%col+(offset%col>=split ? split : 0);
        }
        var queue=new Queue<int>();
        var prev=new Dictionary<int,(int Parent,int Wire)>();
        var targets=new HashSet<int>();
        foreach (var pin in Terminals.Values)
        {
            if (pin.Pin==Terminals[ground].Pin) targets.Add(Key(pin.Id));
            if (pin.Pin==Terminals[source].Pin && prev.TryAdd(Key(pin.Id),(-1,0)))
                queue.Enqueue(Key(pin.Id));
        }
        var links=new Dictionary<int,List<(int To,int Wire)>>();
        void Add(int a,int b,int wire)
        {
            if (!links.TryGetValue(a,out var list)) links[a]=list=new();
            list.Add((b,wire));
        }
        foreach (var w in Wires.Values)
        {
            int a=Key(w.A), b=Key(w.B);
            Add(a,b,w.Id);
            Add(b,a,w.Id);
        }
        while (queue.TryDequeue(out int t))
        {
            if (targets.Contains(t))
            {
                var path=new List<int>();
                for (int k=t;prev[k].Parent>=0;k=prev[k].Parent) path.Add(prev[k].Wire);
                path.Reverse();
                return path.ToArray();
            }
            if (links.TryGetValue(t,out var list))
                foreach (var link in list)
                    if (prev.TryAdd(link.To,(t,link.Wire))) queue.Enqueue(link.To);
        }
        return Array.Empty<int>();
    }

    public Net Network(int terminal)
    {
        if (_dirty) Rebuild();
        return _nets[terminal];
    }

    private void Rebuild()
    {
        _nets.Clear();
        var adjacency = new Dictionary<int,List<int>>();
        var strips = new Dictionary<(int,int),int>();
        var rails = new Dictionary<int,int>();
        void Join(int a,int b) { adjacency[a].Add(b); adjacency[b].Add(a); }
        foreach (var t in Terminals.Values)
        {
            adjacency[t.Id]=new();
            if (t.Pin is -2 or -3 && !rails.TryAdd(t.Pin,t.Id)) Join(t.Id,rails[t.Pin]);
        }
        foreach (var t in Terminals.Values)
        {
            if (t.Owner.Behavior!="breadboard") continue;
            var key = (t.Owner.First,Strip(t.Id-t.Owner.First,t.Owner.Count));
            if (!strips.TryAdd(key,t.Id)) Join(t.Id,strips[key]);
        }
        // Unsupported pads still occupy a physical hole but never join its net.
        foreach (var c in _contacts)
            if (Terminals[c.Key].Pin!=-1) Join(c.Key,c.Value);
        foreach (var w in Wires.Values) Join(w.A,w.B);
        var seen = new HashSet<int>();
        foreach (var start in adjacency.Keys)
        {
            if (!seen.Add(start)) continue;
            var members = new List<int>{start};
            for (int i=0;i<members.Count;i++)
                foreach (var other in adjacency[members[i]])
                    if (seen.Add(other)) members.Add(other);
            members.Sort();
            var net=new Net(members[0],members.ToArray(),members.Select(t=>Terminals[t].Pin).Where(p=>p!=-4).Distinct().ToArray());
            foreach (int t in members) _nets[t]=net;
        }
        _dirty=false;
    }

    public void External(int id,int mask) => _external[id]=mask;
    public Signal Resolve(int terminal, int[] levels)
    {
        var net=Network(terminal);
        int mask=0;
        foreach (var pin in net.Pins)
        {
            if (pin>=0) mask |= levels[pin] switch {0=>1,1=>2,-2=>3,_=>0};
            else if (pin==-2) mask|=1;
            else if (pin==-3) mask|=2;
        }
        // GPIO snapshots already include the worker's pulls and external drives.
        if (!net.Pins.Any(p=>p>=0))
            foreach (int t in net.Members) mask |= _external.GetValueOrDefault(t);
        int bits=(mask&3)!=0 ? mask&3 : mask>>2;
        return bits==3 ? Signal.Conflict : (Signal)(bits-1);
    }
}
