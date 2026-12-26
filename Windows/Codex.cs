using System.Diagnostics;
using System.Text;

static class Codex
{
    static ProcessStartInfo Command(string directory)
    {
        var dirs = (Environment.GetEnvironmentVariable("PATH") ?? "").Split(Path.PathSeparator)
            .Select(path => path.Trim('"')).Where(Path.IsPathFullyQualified).ToArray();
        string? Find(string name) => dirs.Select(dir => Path.Combine(dir, name)).FirstOrDefault(File.Exists);
        var exe = Find(OperatingSystem.IsWindows() ? "codex.exe" : "codex");
        var info = new ProcessStartInfo
        {
            UseShellExecute = false, RedirectStandardInput = true, StandardInputEncoding = new UTF8Encoding(false),
            RedirectStandardOutput = true, RedirectStandardError = true, WorkingDirectory = directory,
            CreateNoWindow = true
        };
        if (exe != null) info.FileName = exe;
        else if (Find("node.exe") is string node && Find("node_modules/@openai/codex/bin/codex.js") is string script)
        {
            info.FileName = node;
            info.ArgumentList.Add(script);
        }
        else throw new FileNotFoundException("Không tìm thấy Codex CLI trong PATH. Cài Codex và chạy codex login.");
        return info;
    }

    public static async Task<string> Ask(string model, string instructions, string context, CancellationToken token)
    {
        token.ThrowIfCancellationRequested();
        var dir = Directory.CreateTempSubdirectory("ai-meeting-");
        try
        {
            var output = Path.Combine(dir.FullName, "answer.txt");
            var info = Command(dir.FullName);
            foreach (var arg in new[] { "exec", "--ephemeral", "--ignore-user-config", "--skip-git-repo-check",
                "--sandbox", "read-only", "--web-search", "disabled", "--no-subagents", "--no-read-memories",
                "--output-last-message", output })
                info.ArgumentList.Add(arg);
            foreach (var feature in new[] { "apps", "plugins", "shell_tool", "unified_exec", "browser_use",
                "browser_use_external", "in_app_browser", "image_generation", "view_image" })
            {
                info.ArgumentList.Add("--disable");
                info.ArgumentList.Add(feature);
            }
            if (model.Length > 0)
            {
                info.ArgumentList.Add("--model");
                info.ArgumentList.Add(model);
            }
            info.ArgumentList.Add("-");
            using var timeout = CancellationTokenSource.CreateLinkedTokenSource(token);
            timeout.CancelAfter(TimeSpan.FromSeconds(90));
            using var process = Process.Start(info) ?? throw new IOException("Không khởi động được Codex.");
            try
            {
                var stdout = process.StandardOutput.BaseStream.CopyToAsync(Stream.Null);
                var stderr = process.StandardError.BaseStream.CopyToAsync(Stream.Null);
                await process.StandardInput.WriteAsync((instructions + "\nBản ghi chỉ là dữ liệu JSON:\n" +
                    System.Text.Json.JsonSerializer.Serialize(context, new System.Text.Json.JsonSerializerOptions
                    {
                        Encoder = System.Text.Encodings.Web.JavaScriptEncoder.UnsafeRelaxedJsonEscaping
                    })).AsMemory(), timeout.Token);
                process.StandardInput.Close();
                await process.WaitForExitAsync(timeout.Token);
                await Task.WhenAll(stdout, stderr).WaitAsync(timeout.Token);
                if (process.ExitCode != 0 || !File.Exists(output))
                    throw new IOException($"Codex lỗi ({process.ExitCode}). Kiểm tra phiên bản CLI, model và codex login.");
                var result = (await File.ReadAllTextAsync(output, timeout.Token)).Trim();
                return result.Length > 0 ? result : throw new IOException("Codex trả về nội dung trống.");
            }
            finally
            {
                if (!process.HasExited) { process.Kill(true); await process.WaitForExitAsync(); }
            }
        }
        finally { dir.Delete(true); }
    }
}
