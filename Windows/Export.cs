static class Export
{
    public static readonly Dictionary<string, string> Options = new()
    {
        ["notes"] = "Ghi chú",
        ["transcript"] = "Bản ghi lời nói",
        ["summary"] = "Tóm tắt",
        ["meeting"] = "Gộp các phần đã có"
    };

    public static string Read(string folder, string kind)
    {
        var sections = new List<string>();
        foreach (var (name, title) in Options)
        {
            if (name == "meeting" || (kind != "meeting" && kind != name)) continue;
            var path = Path.Combine(folder, name + ".md");
            if (!File.Exists(path)) continue;
            var text = File.ReadAllText(path);
            if (string.IsNullOrWhiteSpace(text)) continue;
            if (kind != "meeting") return text;
            sections.Add($"## {title}\n\n{text.Trim()}");
        }
        if (sections.Count == 0) throw new InvalidDataException("Buổi họp này chưa có nội dung đã chọn để xuất.");
        return $"# {Path.GetFileName(folder)}\n\n" + string.Join("\n\n", sections) + "\n";
    }

    public static void Write(string path, string text)
    {
        string[] reserved = ["transcript.md", "notes.md", "summary.md", "calls.md", "alerts.md"];
        if (File.Exists(path) && reserved.Contains(Path.GetFileName(path), StringComparer.OrdinalIgnoreCase))
            throw new IOException("Hãy chọn tên khác để giữ nguyên tệp gốc.");
        var temp = Path.Combine(Path.GetDirectoryName(path)!, Path.GetRandomFileName());
        try
        {
            File.WriteAllText(temp, text);
            File.Move(temp, path, true);
        }
        finally { File.Delete(temp); }
    }
}
