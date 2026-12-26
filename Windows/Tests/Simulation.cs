using System.Net;
using System.Text.Json;

static class Simulation
{
    public static async Task Test(string model, short[] samples, Action<bool> check)
    {
        using var server = new HttpListener();
        var url = $"http://127.0.0.1:{Random.Shared.Next(20000, 40000)}/";
        server.Prefixes.Add(url);
        server.Start();
        var temp = Directory.CreateTempSubdirectory();
        try
        {
            var settings = new Settings("Khang", "điểm danh", url + "v1", "test", true);
            var session = new Session(settings, "sample", _ => { }, (_, _) => { },
                (audio, _, _) =>
                {
                    foreach (var packet in samples.Chunk(160)) audio.Push(packet);
                }, temp.FullName);
            var run = Task.Run(() => session.Run(CancellationToken.None, model));
            for (int i = 0; i < 2; i++)
            {
                var ctx = await server.GetContextAsync().WaitAsync(TimeSpan.FromSeconds(15));
                check(ctx.Request.HttpMethod == "POST" && ctx.Request.RawUrl == "/v1/chat/completions");
                check(ctx.Request.Headers["Authorization"] == "Bearer sample");
                using var json = await JsonDocument.ParseAsync(ctx.Request.InputStream);
                var context = json.RootElement.GetProperty("messages")[1].GetProperty("content").GetString()!;
                check(context.Contains(i == 0 ? "khang" : "test result"));
                ctx.Response.ContentType = "application/json";
                await ctx.Response.OutputStream.WriteAsync("""{"choices":[{"message":{"content":"test result"}}]}"""u8.ToArray());
                ctx.Response.Close();
            }
            await run;
            check(session.CanAsk);
            session.CancelRequests();
            check(!session.CanAsk);
            var dir = temp.GetDirectories().Single();
            foreach (var name in new[] { "transcript", "calls", "alerts", "notes", "summary" })
                check(File.ReadAllText(Path.Combine(dir.FullName, name + ".md")).Length > 0);
        }
        finally { temp.Delete(true); }
    }
}
