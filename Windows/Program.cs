using System.Diagnostics;
using System.Media;
using System.Text.Json;

static class Program
{
    [STAThread]
    static void Main()
    {
        ApplicationConfiguration.Initialize();
        if (!OperatingSystem.IsWindowsVersionAtLeast(10, 0, 22000))
        {
            MessageBox.Show("Ứng dụng yêu cầu Windows 11.");
            return;
        }
        using var instance = new Mutex(true, @"Local\AIMeeting.Zoom", out bool first);
        if (!first) { MessageBox.Show("AI Meeting đang chạy."); return; }
        Application.Run(new MeetingForm());
    }
}

sealed partial class MeetingForm : Form
{
    readonly string config = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
        "AI Meeting", "config.json");
    readonly TextBox names = new(), topics = new(), endpoint = new(), model = new(), key = new() { UseSystemPasswordChar = true };
    readonly CheckBox ai = new() { Text = "Bật AI để ghi chú, tóm tắt và hỏi đáp", AutoSize = true };
    readonly CheckBox alarm = new() { Text = "Lặp âm báo khi gọi tên cho đến khi xác nhận", AutoSize = true };
    readonly TextBox link = new() { PlaceholderText = "Dán link Zoom hoặc thư mời" };
    readonly DateTimePicker when = new() { Format = DateTimePickerFormat.Custom, CustomFormat = "dd/MM/yyyy HH:mm", Value = DateTime.Now.AddMinutes(10) };
    readonly Button schedule = new() { Text = "Hẹn giờ", AutoSize = true };
    readonly Button start = new() { Text = "Bắt đầu nghe", AutoSize = true, BackColor = Color.Teal, ForeColor = Color.White, FlatStyle = FlatStyle.Flat };
    readonly Label status = new() { AutoSize = true, Padding = new Padding(6, 8, 0, 0), Text = "Sẵn sàng" };
    readonly RichTextBox log = new() { ReadOnly = true, DetectUrls = false, BackColor = Color.White, BorderStyle = BorderStyle.None };
    readonly TextBox question = new() { PlaceholderText = "Hỏi về bản ghi hiện tại…" };
    readonly Button ask = new() { Text = "Hỏi AI", AutoSize = true };
    readonly System.Windows.Forms.Timer timer = new() { Interval = 1000 };
    readonly TabControl tabs = new() { Dock = DockStyle.Fill };
    readonly TabPage options = new("Cài đặt");
    CancellationTokenSource? stop;
    Session? current;
    Form? popup;
    DateTime nextRing;
    bool ringing, closing;

    static FlowLayoutPanel Row(params Control[] children)
    {
        var row = new FlowLayoutPanel { AutoSize = true, Dock = DockStyle.Fill, WrapContents = true };
        row.Controls.AddRange(children);
        return row;
    }

    static TableLayoutPanel MakePanel(TabPage page)
    {
        var panel = new TableLayoutPanel { Dock = DockStyle.Fill, ColumnCount = 1, Padding = new Padding(14), AutoScroll = true };
        panel.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100));
        page.Controls.Add(panel);
        return panel;
    }

    static void Add(TableLayoutPanel panel, Control control, bool fill = false)
    {
        control.Dock = DockStyle.Fill;
        panel.RowStyles.Add(fill ? new RowStyle(SizeType.Percent, 100) : new RowStyle(SizeType.AutoSize));
        panel.Controls.Add(control, 0, panel.RowCount++);
    }

    static void Field(TableLayoutPanel panel, string title, Control control)
    {
        Add(panel, new Label { Text = title, AutoSize = true, Padding = new Padding(0, 9, 0, 2) });
        Add(panel, control);
    }

    public MeetingForm()
    {
        Text = "AI Meeting   /   Zoom";
        Font = new Font("Segoe UI", 10.5f);
        MinimumSize = new Size(630, 510);
        Size = new Size(840, 680);
        StartPosition = FormStartPosition.CenterScreen;
        var home = new TabPage("Cuộc họp");
        var calendar = new TabPage("Lịch họp");
        tabs.TabPages.AddRange([home, options, calendar]);
        Controls.Add(tabs);
        var main = MakePanel(home);
        var open = new Button { Text = "Mở ghi chú", AutoSize = true };
        var export = new Button { Text = "Xuất ▾", AutoSize = true };
        export.Click += (_, _) => ShowExport(export);
        Add(main, Row(start, open, export, status));
        Add(main, log, true);
        Add(main, question);
        Add(main, Row(ask, restore));
        var setup = MakePanel(options);
        Field(setup, "Tên và nhóm cần báo, cách nhau bằng dấu phẩy", names);
        Field(setup, "Từ khóa cần báo", topics);
        Add(setup, alarm);
        Add(setup, ai);
        SetupFeatures(setup, calendar);
        Field(setup, "Base URL tương thích OpenAI, gồm /v1 nếu cần", endpoint);
        Field(setup, "Model", model);
        Field(setup, "API key · chỉ giữ trong phiên mở app", key);
        var save = new Button { Text = "Lưu cài đặt", AutoSize = true };
        Add(setup, Row(save));
        var data = new Settings();
        try { if (File.Exists(config)) data = JsonSerializer.Deserialize<Settings>(File.ReadAllText(config)) ?? data; }
        catch (Exception e) { MessageBox.Show(e.Message); }
        names.Text = data.Names;
        topics.Text = data.Topics;
        endpoint.Text = data.Endpoint;
        model.Text = data.Model;
        ai.Checked = data.AI;
        alarm.Checked = data.Alarm;
        mute.Checked = data.Mute;
        codex.Checked = data.Codex;
        codexModel.Text = data.CodexModel;
        recipient.Text = data.Recipient;
        if (!File.Exists(config)) tabs.SelectedTab = options;
        save.Click += (_, _) => { if (Save() != null) tabs.SelectedTab = home; };
        start.Click += (_, _) => { if (stop == null) BeginMeeting(); else StopMeeting(); };
        open.Click += (_, _) =>
        {
            try { Directory.CreateDirectory(Session.Root); Open(Session.Root); }
            catch (Exception e) { MessageBox.Show(e.Message); }
        };
        ask.Enabled = false;
        void InvalidateAI(object? sender, EventArgs e)
        {
            if (stop != null) return;
            current?.CancelRequests();
            ask.Enabled = false;
        }
        ai.CheckedChanged += InvalidateAI;
        codex.CheckedChanged += InvalidateAI;
        codexModel.TextChanged += InvalidateAI;
        foreach (var input in new[] { key, endpoint, model }) input.TextChanged += InvalidateAI;
        ask.Click += async (_, _) =>
        {
            if (current == null || question.Text.Trim() == "" || log.TextLength == 0) return;
            ask.Enabled = false;
            var session = current;
            try
            {
                var answer = await session.Question(question.Text);
                if (current == session && !IsDisposed) Append("AI · " + answer, null);
            }
            catch (OperationCanceledException) when (!session.CanAsk) { }
            catch (Exception e) { if (!IsDisposed && !closing && current == session) MessageBox.Show(e.Message); }
            finally { if (!IsDisposed && current == session) ask.Enabled = session.CanAsk; }
        };
        timer.Tick += (_, _) => Tick();
        timer.Start();
        FormClosing += (_, e) =>
        {
            current?.CancelRequests();
            if (stop == null) { timer.Dispose(); popup?.Close(); return; }
            e.Cancel = true;
            closing = true;
            StopMeeting();
        };
    }

    void ShowExport(Button button)
    {
        var menu = new ContextMenuStrip();
        menu.Closed += (_, _) => BeginInvoke(menu.Dispose);
        var previous = new ToolStripMenuItem("Buổi họp khác");
        var folder = current?.Folder;
        foreach (var (kind, title) in Export.Options)
        {
            if (folder != null) menu.Items.Add(title, null, (_, _) => SaveExport(kind, folder));
            previous.DropDownItems.Add(title, null, (_, _) => SaveExport(kind, null));
        }
        menu.Items.Add(previous);
        menu.Show(button, 0, button.Height);
    }

    void SaveExport(string kind, string? folder)
    {
        try
        {
            if (folder == null)
            {
                using var picker = new FolderBrowserDialog
                {
                    InitialDirectory = Session.Root,
                    Description = "Chọn thư mục của một buổi họp",
                    UseDescriptionForTitle = true,
                    ShowNewFolderButton = false
                };
                if (picker.ShowDialog(this) != DialogResult.OK) return;
                folder = picker.SelectedPath;
            }
            var snapshot = Export.Read(folder, kind);
            using var save = new SaveFileDialog
            {
                Filter = "Markdown (*.md)|*.md",
                FileName = $"{Path.GetFileName(folder)} - {kind}.md",
                DefaultExt = "md",
                OverwritePrompt = true
            };
            if (save.ShowDialog(this) != DialogResult.OK) return;
            Export.Write(save.FileName, snapshot);
            status.Text = "Đã xuất " + Path.GetFileName(save.FileName);
        }
        catch (Exception e) { MessageBox.Show(this, e.Message, "Xuất cuộc họp"); }
    }

    static void Open(string target) => Process.Start(new ProcessStartInfo(target) { UseShellExecute = true });

    Settings? Save()
    {
        try
        {
            if (ai.Checked && !codex.Checked)
            {
                Meeting.Endpoint(endpoint.Text.Trim());
                if (string.IsNullOrWhiteSpace(model.Text)) throw new ArgumentException("Hãy nhập tên model.");
            }
            var data = new Settings(names.Text, topics.Text, endpoint.Text.Trim(), model.Text.Trim(), ai.Checked, alarm.Checked,
                codex.Checked, mute.Checked, recipient.Text.Trim(), codexModel.Text.Trim());
            Directory.CreateDirectory(Path.GetDirectoryName(config)!);
            File.WriteAllText(config, JsonSerializer.Serialize(data));
            return data;
        }
        catch (Exception e) { MessageBox.Show(e.Message); return null; }
    }

    void Tick()
    {
        if (ringing && DateTime.Now >= nextRing)
        {
            SystemSounds.Exclamation.Play();
            nextRing = DateTime.Now.AddSeconds(3);
        }
        CheckCalendar();
    }

    void Append(string text, string? alert)
    {
        log.AppendText(text + Environment.NewLine + Environment.NewLine);
        log.SelectionStart = log.TextLength;
        log.ScrollToCaret();
        if (alert == null || closing || stop?.IsCancellationRequested != false) return;
        SystemSounds.Exclamation.Play();
        if (alarm.Checked && alert.StartsWith("Gọi tên") && !ringing)
        {
            ringing = true;
            nextRing = DateTime.Now.AddSeconds(10);
        }
        if (popup == null)
        {
            popup = new Form { TopMost = true, Size = new Size(470, 260), Font = Font, StartPosition = FormStartPosition.CenterScreen };
            var ok = new Button { Text = "Đã xem", Dock = DockStyle.Bottom, Height = 44 };
            ok.Click += (_, _) => popup?.Close();
            popup.FormClosed += (_, _) => { popup = null; ringing = false; pending?.Cancel(); };
            popup.Controls.Add(new RichTextBox { ReadOnly = true, Dock = DockStyle.Fill, DetectUrls = false });
            popup.Controls.Add(ok);
            popup.Show();
        }
        if (alert.StartsWith("Gọi tên"))
        {
            audio?.RestoreSound();
            var name = alert["Gọi tên · ".Length..];
            if (Reply.Direct(text, name)) _ = SendReply(true);
        }
        popup.Text = alert;
        ((RichTextBox)popup.Controls[0]).AppendText(text + "\n");
    }

    void StopMeeting()
    {
        autoReply.Checked = false;
        popup?.Close();
        if (stop?.IsCancellationRequested == true)
        {
            current?.CancelRequests();
            ask.Enabled = false;
            start.Enabled = false;
        }
        stop?.Cancel();
        start.Text = "Hủy tác vụ AI";
        status.Text = "Đang lưu…";
    }

    async void BeginMeeting()
    {
        var data = Save();
        if (data == null) return;
        tabs.SelectedIndex = 0;
        current?.CancelRequests();
        nextReply = default;
        log.Clear();
        popup?.Close();
        options.Enabled = false;
        start.Text = "Dừng";
        status.Text = "Đang mở Gipformer…";
        stop = new CancellationTokenSource();
        audio = new ZoomAudio { MuteAtStart = data.Mute };
        restore.Enabled = data.Mute;
        current = new Session(data, key.Text.Trim(),
            s => BeginInvoke(() => status.Text = s),
            (text, alert) => BeginInvoke(() => Append(text, alert)), audio.Run, Session.Root);
        ask.Enabled = data.AI;
        try
        {
            await Task.Run(() => current.Run(stop.Token, Path.Combine(AppContext.BaseDirectory, "model")));
            status.Text = "Đã dừng";
        }
        catch (Exception e) { status.Text = "Đã dừng do lỗi"; if (!closing) MessageBox.Show(e.Message); }
        finally
        {
            popup?.Close();
            audio = null;
            restore.Enabled = autoReply.Checked = false;
            stop.Dispose();
            stop = null;
            options.Enabled = start.Enabled = true;
            start.Text = "Bắt đầu nghe";
            if (closing) Close();
        }
    }
}
