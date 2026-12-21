using Godot;
using System;
using System.Collections.Generic;
using System.Text.RegularExpressions;

// Lightweight lexical completion. No toolchain or language server required.
public partial class CCompletion : RefCounted
{
    private const string Keywords = "auto break case char const continue default do double else enum extern float for goto if inline int long register restrict return short signed sizeof static struct switch typedef union unsigned void volatile while _Bool _Static_assert _Atomic uint8_t uint16_t uint32_t uint64_t int8_t int16_t int32_t int64_t uintptr_t size_t NULL define include ifdef ifndef endif pragma";
    private static readonly Regex Token = new(
        """//[^\n]*|/\*[\s\S]*?(?:\*/|\z)|"(?:\\.|[^"\\\n])*(?:"|$)|'(?:\\.|[^'\\\n])*(?:'|$)|\b[A-Za-z_]\w*\b""",
        RegexOptions.Multiline | RegexOptions.CultureInvariant);
    private readonly Dictionary<string,int> _project = new(StringComparer.Ordinal);
    private static readonly HashSet<string> Builtins = new(Keywords.Split(' '));

    public void reset_symbols()
    {
        _project.Clear();
        _symbols.Clear();
        _active = -1;
        _buffer = "";
    }

    private static void Index(string text, Dictionary<string,int> symbols)
    {
        foreach (var match in Token.EnumerateMatches(text))
        {
            char ch = text[match.Index];
            if (ch is '/' or '"' or '\'' || match.Length>128) continue;
            int end = match.Index+match.Length;
            while (end<text.Length && text[end] is ' ' or '\t') end++;
            string word = text.Substring(match.Index,match.Length);
            if (Builtins.Contains(word)) continue;
            if (end<text.Length && text[end]=='(') symbols[word]=1;
            else symbols.TryAdd(word,0);
            if (symbols.Count>=4096) break;
        }
    }

    public void add_file(string text) => Index(text,_project);

    public Godot.Collections.Dictionary<string,int> suggest(string text, string before, bool force)
    {
        var result = new Godot.Collections.Dictionary<string,int>();
        int start=before.Length;
        while (start>0 && (char.IsAsciiLetterOrDigit(before[start-1]) || before[start-1]=='_')) start--;
        var prefix=before[start..];
        if ((!force && prefix.Length<2) || prefix.Length>128 || (prefix.Length>0 && char.IsDigit(prefix[0])))
            return result;
        // A marker inside a comment or literal is consumed by that token.
        var probe = before[..start]+" completion_here";
        int last = -1;
        foreach (var match in Token.EnumerateMatches(probe)) last = match.Index;
        if (last!=start+1) return result;
        var local=new Dictionary<string,int>(StringComparer.Ordinal);
        Index(text,local);
        void Add(string name,int kind)
        {
            if (result.Count<80 && name!=prefix && name.StartsWith(prefix,StringComparison.Ordinal))
                result[name]=kind;
        }
        foreach (var pair in local) Add(pair.Key,pair.Value);
        foreach (var pair in _project) Add(pair.Key,pair.Value);
        foreach (var word in Builtins) Add(word,2);
        return result;
    }
}
