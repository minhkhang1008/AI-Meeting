using System.Globalization;
using System.Text;
using System.Text.RegularExpressions;
using SherpaOnnx;

record Settings(string Names = "", string Topics = "hạn nộp, deadline, điểm danh, giao bài tập, đổi lịch",
    string Endpoint = "", string Model = "", bool AI = false, bool Alarm = true,
    bool Codex = false, bool Mute = false, string Recipient = "", string CodexModel = "");

static class Meeting
{
    static string Words(string value)
    {
        var lower = value.ToLowerInvariant().Replace('đ', 'd').Normalize(NormalizationForm.FormD);
        var plain = Regex.Replace(lower, @"\p{Mn}", "");
        return Regex.Replace(plain, @"[^\p{L}\p{N}]+", " ").Trim();
    }

    public static string? Match(string text, string phrases)
    {
        var line = $" {Words(text)} ";
        return phrases.Split([',', ';', '\n'], StringSplitOptions.TrimEntries)
            .FirstOrDefault(p => Words(p) is { Length: > 0 } w && line.Contains($" {w} "));
    }

    public static Uri Endpoint(string address)
    {
        if (!Uri.TryCreate(address.TrimEnd('/') + "/chat/completions", UriKind.Absolute, out var uri)
            || !(uri.Scheme == "https" || (uri.Scheme == "http" && uri.IsLoopback))
            || uri.UserInfo != "" || uri.Query != "" || uri.Fragment != "")
            throw new ArgumentException("Dùng URL HTTPS hoặc HTTP trên localhost, ví dụ http://127.0.0.1:8080/v1");
        return uri;
    }

    public static Uri ZoomLink(string text)
    {
        var match = Regex.Match(text, @"https://(?:[a-zA-Z0-9-]+\.)*zoom\.us/j/[0-9]{9,11}(?:\?[^\s<>]*)?(?=$|\s|>)");
        if (!match.Success) throw new ArgumentException("Cần link https://…zoom.us/j/… có ID 9–11 chữ số.");
        return new Uri(match.Value);
    }
}

class Phrases(Action<float[]> emit)
{
    readonly List<float> audio = new();
    int speech, quiet;
    public void Push(short[] packet)
    {
        if (packet.Length == 0) return;
        double power = 0;
        foreach (var sample in packet)
        {
            float f = sample / 32768f;
            power += f * f;
            audio.Add(f);
        }
        if (power / packet.Length > 0.003 * 0.003)
        {
            speech += packet.Length;
            quiet = 0;
        }
        else quiet += packet.Length;

        if (speech == 0 && audio.Count > 4800) audio.RemoveRange(0, audio.Count - 4800);
        if (audio.Count >= 96000 || (speech > 0 && quiet >= 8800)) Flush();
    }

    public void Flush()
    {
        if (speech >= 2400) emit(audio.ToArray());
        audio.Clear();
        speech = quiet = 0;
    }
}

sealed class Speech : IDisposable
{
    readonly OfflineRecognizer recognizer;
    public Speech(string folder)
    {
        string FilePath(string name)
        {
            var file = Path.Combine(folder, name);
            if (!File.Exists(file)) throw new FileNotFoundException("Thiếu model " + file);
            return file;
        }
        var config = new OfflineRecognizerConfig();
        config.ModelConfig.Transducer.Encoder = FilePath("encoder.onnx");
        config.ModelConfig.Transducer.Decoder = FilePath("decoder.onnx");
        config.ModelConfig.Transducer.Joiner = FilePath("joiner.onnx");
        config.ModelConfig.Tokens = FilePath("tokens.txt");
        config.ModelConfig.NumThreads = 2;
        config.FeatConfig.SampleRate = 16000;
        config.FeatConfig.FeatureDim = 80;
        recognizer = new OfflineRecognizer(config);
    }

    public string Decode(float[] samples)
    {
        if (!samples.Any(s => Math.Abs(s) > 0.003f)) return "";
        using var stream = recognizer.CreateStream();
        stream.AcceptWaveform(16000, samples);
        recognizer.Decode(stream);
        return stream.Result.Text.Trim().Normalize().ToLowerInvariant();
    }

    public void Dispose() => recognizer.Dispose();
}
