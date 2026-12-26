using System.Text.RegularExpressions;

record Appointment(string Link, DateTime At, DayOfWeek[] Days)
{
    public static readonly string[] Labels = ["CN", "T2", "T3", "T4", "T5", "T6", "T7"];
    public Appointment? Next(DateTime from)
    {
        if (Days.Length == 0) return At >= from ? this : null;
        var next = from.Date.Add(At.TimeOfDay);
        if (next < from) next = next.AddDays(1);
        for (int i = 0; i < 7; i++, next = next.AddDays(1))
            if (Days.Contains(next.DayOfWeek)) return this with { At = next };
        throw new InvalidDataException("Ngày lặp không hợp lệ.");
    }
    public Appointment? AfterCheck(DateTime now)
    {
        if (At > now) return this;
        // After a long shutdown a newer occurrence may still be within the grace period.
        var cutoff = now.AddMinutes(-20);
        return Next(At < cutoff ? cutoff : now.AddTicks(1));
    }
    public override string ToString() =>
        $"{At:dd/MM/yyyy HH:mm}   ·   {Meeting.ZoomLink(Link).Segments.Last()}   ·   " +
        (Days.Length == 0 ? "Một lần" : string.Join(", ", Days.Select(day => Labels[(int)day])));
}

static class Reply
{
    public const string Default = "Dạ em xin phép trả lời sau ạ.";
    public static bool Person(string name) =>
        !string.IsNullOrWhiteSpace(name) && name.Length <= 80 && !name.Any(char.IsControl)
        && Meeting.Match(name, "everyone, everyone in meeting, all, tất cả, mọi người, cả nhóm, everyone and anyone") == null;

    public static bool PrivateTarget(string label, string name)
    {
        if (!Person(name)) return false;
        var expected = Regex.Escape(name.Trim().Normalize());
        return Regex.IsMatch(label.Trim().Normalize(),
            @"^(?:(?:To|Send to|Gửi đến|Gửi tới)\s*:?\s*)?" + expected +
            @"\s*\((?:Privately|Private|Direct message|Riêng tư|Riêng|Tin nhắn riêng)\)$",
            RegexOptions.IgnoreCase | RegexOptions.CultureInvariant);
    }

    public static bool Direct(string text, string name) =>
        Meeting.Match(text, $"{name} ơi, mời {name}, gọi {name}, nhờ {name}, {name} trả lời, {name} bật mic, {name} có ở đây, {name} có nghe, {name} đâu, {name} giúp") != null;

    public static bool Safe(string text) =>
        text.Length is > 0 and <= 160 && !text.Any(char.IsControl) && text.Any(char.IsLetter)
        && Regex.Split(text.Trim(), @"\s+").Length <= 20
        && Meeting.Match(text, "có mặt, em đây, đang nghe, nghe rõ, vẫn nghe, đã nộp, nộp rồi, đã làm, làm xong, đã xong, xong rồi, mạng, mất mic, em hứa, em nhận, em đồng ý, đang ngủ, ngủ quên") == null;
}

// Restore only the mute applied by this meeting. Pre-muted sessions belong to the user.
sealed class SessionMute(Func<bool> read, Action<bool> write) : IDisposable
{
    public bool Applied { get; private set; }
    public void Start(bool enabled)
    {
        if (!enabled || read()) return;
        write(true);
        Applied = true;
    }
    public bool Restore()
    {
        if (!Applied) return false;
        write(false);
        Applied = false;
        return true;
    }
    public void Dispose() => Restore();
}
