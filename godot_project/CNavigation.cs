using System;
using System.Collections.Generic;
using System.Linq;
using System.Text.RegularExpressions;

public partial class CCompletion
{
    private record Symbol(string Name, int File, int Line, int Column, int Rank, string Args);
    private readonly List<Symbol> _symbols = new();
    private int _active = -1;
    private string _buffer = "";
    private static readonly Regex Declaration = new(
        @"(?m)^[ \t]*(?:#[ \t]*define[ \t]+(?<macro>[a-zA-Z_]\w*)|(?!(?:return|if|while|else|switch|for|case|goto)\b)(?:[a-zA-Z_]\w*[ \t*]+){1,8}(?<id>[a-zA-Z_]\w*)\s*(?:\((?<args>[^();{}]{0,1024})\)\s*(?<end>[{;])|(?=[=;\[])))",
        RegexOptions.CultureInvariant);
    private static string Mask(string text) => Token.Replace(text, m =>
        m.Value[0] is '/' or '"' or '\'' ? Regex.Replace(m.Value, @"[^\n]", " ") : m.Value);

    public void index_source(int file, string text, bool active)
    {
        if (active)
        {
            if (_active == file && _buffer == text) return;
            _active = file;
            _buffer = text;
        }
        _symbols.RemoveAll(s => s.File == file);
        var clean = Mask(text);
        int line = 0, start = 0, cursor = 0;
        foreach (Match m in Declaration.Matches(clean))
        {
            var macro = m.Groups["macro"];
            var name = macro.Success ? macro : m.Groups["id"];
            while (cursor < name.Index)
                if (clean[cursor++] == '\n') { line++; start = cursor; }
            var args = m.Groups["args"];
            int rank = m.Groups["end"].Value == ";" ? 1 : 2;
            _symbols.Add(new(name.Value, file, line, name.Index-start, rank,
                args.Success ? Regex.Replace(args.Value.Trim(), @"\s+", " ") : ""));
            if (_symbols.Count >= 8192) break;
        }
    }

    private Symbol? Find(string name, bool call) => _symbols
        .Where(s => s.Name == name && (!call || s.Args.Length > 0))
        .OrderByDescending(s => s.Rank).ThenByDescending(s => s.File == _active).FirstOrDefault();

    public int[] definition(string before, string after)
    {
        int pos = before.Length;
        var clean = Mask(before+after);
        int start = pos, end = pos;
        while (start > 0 && IsWord(clean[start-1])) start--;
        while (end < clean.Length && IsWord(clean[end])) end++;
        var symbol = Find(clean[start..end], false);
        return symbol == null ? Array.Empty<int>() : new[] {symbol.File, symbol.Line, symbol.Column};
    }

    private static bool IsWord(char ch) => char.IsAsciiLetterOrDigit(ch) || ch == '_';

    public string signature(string before)
    {
        var clean = Mask(before+"x");
        if (clean[^1] != 'x') return "";
        int depth = 0, arg = 0;
        for (int i = before.Length-1; i >= 0; i--)
        {
            char c = clean[i];
            if (c is ')' or ']' or '}') depth++;
            if (depth > 0)
            {
                if (c is '(' or '[' or '{') depth--;
                continue;
            }
            if (c is ';' or '{') break;
            if (c == ',') arg++;
            if (c != '(') continue;
            while (i > 0 && char.IsWhiteSpace(clean[i-1])) i--;
            int end = i;
            while (i > 0 && IsWord(clean[i-1])) i--;
            var symbol = Find(clean[i..end], true);
            if (symbol == null) break;
            if (symbol.Args == "void") return $"{symbol.Name}(void)   ·   无参数";
            var args = symbol.Args.Split(',');
            if (arg < args.Length) args[arg] = "【"+args[arg].Trim()+"】";
            return $"参数 {arg+1}/{args.Length}    {symbol.Name}({string.Join(",",args)})";
        }
        return "";
    }
}
