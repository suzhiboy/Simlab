using Godot;
using System;
using System.Collections.Generic;
using System.IO;
using System.IO.Compression;
using System.Linq;
using System.Text.Json;
using System.Text.Json.Nodes;
using System.Security.Cryptography;
using System.Text.RegularExpressions;

// Only the installed, pinned ZIP is authoritative. Never extract or run its contents.
public partial class BoardPackage : RefCounted
{
    private static readonly string[] Files = ["manifest.json", "board.json", "pins.json", "README.md", "LICENSE"];

    private static JsonObject Object(byte[] bytes)
    {
        var obj = JsonNode.Parse(bytes)?.AsObject() ?? throw new InvalidDataException();
        _ = obj.Count;
        return obj;
    }

    private static byte[] Read(string path, int limit)
    {
        using var input = File.OpenRead(path);
        if (input.Length > limit) throw new InvalidDataException();
        var bytes = new byte[input.Length];
        input.ReadExactly(bytes);
        return bytes;
    }

    // Read only packed triangles. No scene loader, URI resolution or embedded scripts.
    private static string Positions(byte[] raw)
    {
        if (raw.Length < 28 || BitConverter.ToUInt32(raw) != 0x46546c67 ||
            BitConverter.ToUInt32(raw,4) != 2 || BitConverter.ToUInt32(raw,8) != raw.Length)
            throw new InvalidDataException();
        int n = BitConverter.ToInt32(raw,12);
        if (n < 0 || n > raw.Length-28 || n%4 != 0 || BitConverter.ToUInt32(raw,16) != 0x4e4f534a ||
            BitConverter.ToUInt32(raw,n+24) != 0x004e4942) throw new InvalidDataException();
        int size = raw.Length-n-28;
        var doc = Object(raw[20..(n+20)]);
        if (size == 0 || size%36 != 0 || BitConverter.ToInt32(raw,n+20) != size ||
            doc["asset"]?["version"]?.GetValue<string>() != "2.0" ||
            doc.Any(p => p.Key is not ("asset" or "scene" or "scenes" or "nodes" or "meshes" or
                "buffers" or "bufferViews" or "accessors"))) throw new InvalidDataException();

        // Normalize only the optional defaults accepted by tools/simpack.py.
        doc.TryAdd("scene", 0);
        var primitive = doc["meshes"]![0]!["primitives"]![0]!.AsObject();
        primitive.TryAdd("mode", 4);
        var view = doc["bufferViews"]![0]!.AsObject();
        view.TryAdd("byteOffset", 0);
        view.TryAdd("target", 34962);
        var accessor = doc["accessors"]![0]!.AsObject();
        accessor.TryAdd("byteOffset", 0);
        accessor.Remove("min");
        accessor.Remove("max");
        doc.Remove("asset");
        var layout = JsonNode.Parse("""
            {
              "scene":0, "scenes":[{"nodes":[0]}], "nodes":[{"mesh":0}],
              "meshes":[{"primitives":[{"attributes":{"POSITION":0},"mode":4}]}],
              "buffers":[{}], "bufferViews":[{"buffer":0,"byteOffset":0,"target":34962}],
              "accessors":[{"bufferView":0,"byteOffset":0,"componentType":5126,"type":"VEC3"}]
            }
            """)!;
        layout["buffers"]![0]!["byteLength"] = size;
        layout["bufferViews"]![0]!["byteLength"] = size;
        layout["accessors"]![0]!["count"] = size / 12;
        if (!JsonNode.DeepEquals(doc, layout)) throw new InvalidDataException();
        for (int i=n+28; i<raw.Length; i+=12)
        {
            var point = new Vector3(BitConverter.ToSingle(raw,i), BitConverter.ToSingle(raw,i+4), BitConverter.ToSingle(raw,i+8));
            if (!point.IsFinite() || Math.Abs(point.X) > .031 || point.Y is < -.0021f or > .0081f ||
                Math.Abs(point.Z) > .0121) throw new InvalidDataException();
        }
        return Convert.ToBase64String(raw,n+28,size);
    }

    public string load_board(string folder, string id)
    {
        try
        {
            if (!Regex.IsMatch(id, @"\A[a-z][a-z0-9]{0,15}\.board\.[a-z][a-z0-9-]{0,31}\z")) return "";
            var active = Object(Read(Path.Combine(folder, "active.json"), 65536));
            if (active["manifest"]?["version"] is not JsonValue tag || !tag.TryGetValue<string>(out var version)) return "";
            if (!Regex.IsMatch(version, @"\A1\.(0|[1-9][0-9]{0,4})\.(0|[1-9][0-9]{0,4})\z")) return "";
            var bytes = Read(Path.Combine(folder, version + ".simpack"), 262144);
            var hash = Convert.ToHexString(SHA256.HashData(bytes)).ToLowerInvariant();
            if (hash != active["sha256"]!.GetValue<string>()) return "";
            using var zip = new ZipArchive(new MemoryStream(bytes));
            var files = zip.GetEntry("board.glb") == null ? Files : Files.Append("board.glb").ToArray();
            string positions = "";
            if (zip.Entries.Count != files.Length) return "";
            var doc = new JsonObject();
            foreach (string file in files)
            {
                var entry = zip.GetEntry(file);
                if (entry == null || entry.Length is <= 0 or > 65536 ||
                    ((entry.ExternalAttributes >> 16) & 0xf000) is not (0 or 0x8000)) return "";
                using var input = entry.Open();
                var payload = new byte[entry.Length];
                input.ReadExactly(payload);
                if (input.ReadByte() != -1) return "";
                if (file == "board.glb") positions = Positions(payload);
                if (file.EndsWith(".json")) doc[file] = Object(payload);
            }
            var manifest = doc["manifest.json"]!.AsObject();
            if (manifest["name"] is not JsonValue label || !label.TryGetValue<string>(out var name)) return "";
            if (name.Length is < 1 or > 24 || name.Any(char.IsControl) || string.IsNullOrWhiteSpace(name)) return "";
            var expected = Object(Read(ProjectSettings.GlobalizePath("res://boards/bluepill/manifest.json"), 65536));
            expected["id"] = id;
            expected["version"] = version;
            expected["name"] = name;
            var dependency = manifest["dependencies"]?["simlab.mcu.stm32f103c8"]?.GetValue<string>();
            if (dependency is not ("1.0.0" or "^1.0.0")) return "";
            expected["dependencies"]!["simlab.mcu.stm32f103c8"] = dependency;
            if (doc["pins.json"] is not JsonObject pins || pins.Any(p => p.Value?.GetValueKind() != JsonValueKind.String) ||
                !JsonNode.DeepEquals(expected, manifest) ||
                !JsonNode.DeepEquals(doc["board.json"], Object(Read(ProjectSettings.GlobalizePath("res://boards/bluepill/board.json"), 65536)))) return "";
            return new JsonObject { ["positions"] = positions, ["title"] = name, ["version"] = version, ["sha256"] = hash,
                ["pins"] = doc["pins.json"]!.DeepClone() }.ToJsonString();
        }
        catch (Exception ex) when (ex is IOException or InvalidDataException or UnauthorizedAccessException
            or ArgumentOutOfRangeException or IndexOutOfRangeException or JsonException or InvalidOperationException or ArgumentException or NullReferenceException or NotSupportedException)
        {
            return "";
        }
    }
}
