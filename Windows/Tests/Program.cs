int count = 0;
void Check(bool value)
{
    if (!value) throw new Exception($"Failed check {count + 1}");
    count++;
}
void Invalid(Action action)
{
    try { action(); }
    catch (ArgumentException) { Check(true); return; }
    throw new Exception("Expected rejection");
}
Check(Meeting.Match("Mời KHANG ơi", "Minh, Khang") == "Khang");
Check(Meeting.Match("Kháng sinh", "An") == null);
Check(Meeting.Match("điểm   danh!", "diem danh") != null);
Check(Meeting.Match("abc", ",!") == null);
Check(Meeting.ZoomLink("Mời họp https://us02.zoom.us/j/123456789?pwd=x y").Query == "?pwd=x");
Invalid(() => Meeting.ZoomLink("https://zoom.us.example.com/j/123456789"));
Invalid(() => Meeting.Endpoint("http://example.com"));
Check(Meeting.Endpoint("http://localhost:8080/v1/").AbsolutePath == "/v1/chat/completions");
var blocks = new List<float[]>();
var segmenter = new Phrases(blocks.Add);
short[] tone = Enumerable.Repeat((short)1000, 160).ToArray();
void Feed(short[] data, int n) { for (int i = 0; i < n; i++) segmenter.Push(data); }
Feed(new short[160], 800);
Check(blocks.Count == 0);
Feed(tone, 35);
Feed(new short[160], 60);
Check(blocks.Count == 1);
Feed(tone, 640);
Check(blocks.Count == 2);
segmenter.Flush();
Check(blocks.Count == 3);
var dir = Directory.CreateTempSubdirectory();
try
{
    var original = Path.Combine(dir.FullName, "transcript.md");
    File.WriteAllText(original, "Xin chào");
    Check(Export.Read(dir.FullName, "transcript") == "Xin chào");
    try { Export.Read(dir.FullName, "notes"); Check(false); }
    catch (InvalidDataException) { Check(true); }
    File.WriteAllText(Path.Combine(dir.FullName, "notes.md"), "Ghi chú thử");
    File.WriteAllText(Path.Combine(dir.FullName, "calls.md"), "private");
    var merged = Export.Read(dir.FullName, "meeting");
    Check(merged.Contains("Xin chào") && merged.Contains("Ghi chú thử") && !merged.Contains("private"));
    try { Export.Write(original, merged); Check(false); }
    catch (IOException) { Check(File.ReadAllText(original) == "Xin chào"); }
    var output = Path.Combine(dir.FullName, "out.md");
    Export.Write(output, merged);
    Check(File.ReadAllText(output) == merged);
}
finally { dir.Delete(true); }
if (args.Length > 0)
{
    using var speech = new Speech(args[0]);
    Check(speech.Decode(new float[16000]) == "");
    if (args.Length > 1)
    {
        var bytes = File.ReadAllBytes(args[1]);
        var samples = new short[bytes.Length / 2];
        Buffer.BlockCopy(bytes, 0, samples, 0, bytes.Length);
        var result = speech.Decode(samples.Select(s => s / 32768f).ToArray());
        Console.WriteLine(result);
        Check(result.Length > 0);
        if (args.Contains("--simulate")) await Simulation.Test(args[0], samples, Check);
    }
}
var muted = false;
int writes = 0;
SessionMute Volume() => new(() => muted, value => { writes++; muted = value; });
using (var volume = Volume()) { volume.Start(false); Check(!muted && writes == 0); }
using (var volume = Volume())
{
    volume.Start(true);
    Check(muted && volume.Applied);
    Check(volume.Restore() && !muted);
    Check(!volume.Restore() && writes == 2);
}
using (var volume = Volume()) volume.Start(true);
Check(!muted && writes == 4);
muted = true;
using (var volume = Volume()) { volume.Start(true); Check(!volume.Restore()); }
Check(muted && writes == 4);
var monday = new DateTime(2026, 12, 28, 8, 0, 0, DateTimeKind.Local);
var weekly = new Appointment("https://zoom.us/j/123456789?pwd=hidden", monday, [DayOfWeek.Monday, DayOfWeek.Friday]);
Check(weekly.Next(monday)?.At == monday);
Check(weekly.Next(monday.AddMinutes(1))?.At == monday.AddDays(4));
Check(weekly.Next(monday.AddDays(4).AddSeconds(1))?.At == monday.AddDays(7));
Check(weekly.AfterCheck(monday.AddDays(7).AddMinutes(15))?.At == monday.AddDays(7));
Check(weekly.AfterCheck(monday.AddDays(7).AddMinutes(21))?.At == monday.AddDays(11));
Check(weekly.AfterCheck(monday)?.At == monday.AddDays(4));
Check(!weekly.ToString().Contains("hidden"));
var single = weekly with { Days = [] };
Check(single.Next(monday.AddTicks(1)) == null);
Check(single.Next(monday.AddMinutes(-2)) == single);
var stored = System.Text.Json.JsonSerializer.Deserialize<Appointment>(System.Text.Json.JsonSerializer.Serialize(weekly))!;
Check(stored.Link == weekly.Link && stored.Next(monday.AddHours(1))?.At == monday.AddDays(4));
Check(Reply.PrivateTarget("To: Minh Khang (Privately)", "Minh Khang"));
Check(Reply.PrivateTarget("Gửi tới: Cô Hà (Riêng tư)", "Cô Hà"));
Check(!Reply.PrivateTarget("To: Minh Khang (Privately)", "Khang"));
Check(!Reply.PrivateTarget("To: Everyone (Privately)", "Everyone"));
Check(!Reply.PrivateTarget("Gửi tới: Mọi người (Riêng)", "mọi người"));
Check(!Reply.PrivateTarget("To: Khang", "Khang"));
Check(!Reply.PrivateTarget("To: Kháng (Private)", "Khang"));
Check(Reply.Safe(Reply.Default));
Check(!Reply.Safe("Dạ em CÓ MẶT ạ"));
Check(!Reply.Safe("Dạ em da nop"));
Check(!Reply.Safe("Dạ\nXin chào"));
Check(!Reply.Safe(string.Join(" ", Enumerable.Repeat("chào", 21))));
Check(Reply.Direct("Khang ơi bật mic", "Khang"));
Check(!Reply.Direct("Khang đã báo cáo", "Khang"));
if (args.Contains("--codex"))
{
    var cli = new Session(new Settings(AI: true, Codex: true), "", _ => {}, (_, _) => {}, (_, _, _) => {}, Path.GetTempPath());
    var answer = await cli.Ask("Chỉ trả lời đúng tên thứ trong tuần xuất hiện trong bản ghi.", "Họp vào thứ hai.");
    Console.WriteLine(answer);
    Check(answer.ToLowerInvariant().Contains("hai"));
    cli.CancelRequests();
    try { await cli.Ask("Test", ""); Check(false); } catch (OperationCanceledException) { Check(true); }
}
Console.WriteLine($"{count} checks passed");
