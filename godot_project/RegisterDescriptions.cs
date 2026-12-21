using Godot;
using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Text;
using System.Xml;
using System.Xml.Linq;

// Read the bundled F2 subset only. SVD metadata never initiates a bus read.
public partial class RegisterDescriptions : RefCounted
{
    private record Field(string Name, string Description, int Offset, int Width);
    private record Register(uint Address, string Description, List<Field> Fields);
    private readonly Dictionary<string, Register> _registers = new();

    private static string Text(XElement item, string tag) =>
        item.Element(tag)?.Value.Trim() is { Length: > 0 and <= 100 } text
            ? text : throw new InvalidDataException();

    private static uint Number(XElement item, string tag)
    {
        var value = Text(item, tag);
        return value.StartsWith("0x", StringComparison.OrdinalIgnoreCase)
            ? uint.Parse(value[2..], NumberStyles.HexNumber, CultureInfo.InvariantCulture)
            : uint.Parse(value, NumberStyles.None, CultureInfo.InvariantCulture);
    }

    public bool load_snapshot_svd(string xml)
    {
        _registers.Clear();
        try
        {
            using var input = new StringReader(xml);
            using var reader = XmlReader.Create(input, new XmlReaderSettings
            {
                DtdProcessing = DtdProcessing.Prohibit, XmlResolver = null, MaxCharactersInDocument = 65536
            });
            var device = XElement.Load(reader);
            if (device.Name != "device" || Text(device,"name") != "STM32F103C8" ||
                Number(device,"addressUnitBits") != 8 || Number(device,"width") != 32) return false;
            foreach (var peripheral in device.Element("peripherals")?.Elements("peripheral") ?? [])
            {
                var baseAddress = Number(peripheral, "baseAddress");
                foreach (var register in peripheral.Element("registers")?.Elements("register") ?? [])
                {
                    var key = Text(peripheral, "name") + "_" + Text(register, "name");
                    var address = checked(baseAddress + Number(register, "addressOffset"));
                    var fields = new List<Field>();
                    ulong used = 0;
                    foreach (var field in register.Element("fields")?.Elements("field") ?? [])
                    {
                        uint low = Number(field, "bitOffset"), width = Number(field, "bitWidth");
                        if (low >= 32 || width == 0 || width > 32 - low) throw new InvalidDataException();
                        ulong mask = ((1UL << (int)width) - 1) << (int)low;
                        if ((used & mask) != 0) throw new InvalidDataException();
                        used |= mask;
                        fields.Add(new Field(Text(field, "name"), Text(field, "description"), (int)low, (int)width));
                    }
                    if (fields.Count == 0 || !_registers.TryAdd(key, new Register(address, Text(register, "description"), fields)))
                        throw new InvalidDataException();
                }
            }
            return _registers.Count > 0;
        }
        catch (Exception ex) when (ex is XmlException or InvalidDataException or OverflowException or FormatException)
        {
            _registers.Clear();
            return false;
        }
    }

    public string describe(string key, long value)
    {
        if (!_registers.TryGetValue(key, out var register)) return "";
        var text = new StringBuilder($"{key}    0x{register.Address:X8}    {register.Description}");
        foreach (var field in register.Fields)
        {
            var bits = field.Width == 1 ? $"{field.Offset}" : $"{field.Offset + field.Width - 1}:{field.Offset}";
            var decoded = value < 0 ? "—" : ((value >> field.Offset) & ((1L << field.Width) - 1)).ToString();
            text.Append($"\n[{bits}]  {field.Name} = {decoded}    {field.Description}");
        }
        return text.ToString();
    }
}
