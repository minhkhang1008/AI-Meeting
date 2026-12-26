using System.Media;
using System.Security.Cryptography;
using System.Text.Json;

sealed partial class MeetingForm
{
    readonly CheckBox codex = new() { Text = "Dùng Codex CLI thay cho API", AutoSize = true };
    readonly TextBox codexModel = new() { PlaceholderText = "Để trống để dùng model mặc định của CLI" };
    readonly CheckBox mute = new() { Text = "Tắt tiếng riêng Zoom khi bắt đầu, mở lại khi nghe tên hoặc nhóm", AutoSize = true };
    readonly Button restore = new() { Text = "Mở tiếng Zoom", AutoSize = true, Enabled = false };
    readonly TextBox recipient = new();
    readonly TextBox response = new() { Text = Reply.Default };
    readonly CheckBox autoReply = new() { Text = "Tự gửi chat riêng sau 25 giây không phản hồi", AutoSize = true };
    readonly Button testChat = new() { Text = "Gửi thử…", AutoSize = true };
    readonly CheckedListBox days = new() { CheckOnClick = true, MultiColumn = true, ColumnWidth = 72, Height = 68 };
    readonly ListBox appointments = new();
    readonly string calendarPath = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
        "AI Meeting", "calendar.dat");
    ZoomAudio? audio;
    CancellationTokenSource? pending;
    bool sending;
    DateTime nextReply;

    void SetupFeatures(TableLayoutPanel setup, TabPage calendar)
    {
        Add(setup, mute);
        Add(setup, codex);
        Field(setup, "Model Codex", codexModel);
        void Provider()
        {
            endpoint.Enabled = key.Enabled = model.Enabled = !codex.Checked;
            codexModel.Enabled = codex.Checked;
        }
        codex.CheckedChanged += (_, _) => Provider();
        Provider();
        restore.Click += (_, _) => audio?.RestoreSound();

        var chat = new TabPage("Trả lời riêng");
        tabs.TabPages.Add(chat);
        var panel = MakePanel(chat);
        Field(panel, "Tên chính xác của người đã chọn trong chat riêng Zoom", recipient);
        Field(panel, "Câu trả lời đã duyệt · tối đa 20 từ", response);
        Add(panel, autoReply);
        Add(panel, Row(testChat));
        Add(panel, new Label { AutoSize = true, Text = "Chỉ bật cho buổi đang nghe. Mở sẵn chat riêng trong Zoom.\n" +
            "Di chuyển chuột, gõ phím hoặc đóng cảnh báo để hủy gửi.\n" +
            "Gửi thử sẽ gửi câu trên sau khi bạn xác nhận." });
        void ResetReply()
        {
            autoReply.Checked = false;
            pending?.Cancel();
        }
        recipient.TextChanged += (_, _) => ResetReply();
        response.TextChanged += (_, _) => ResetReply();
        autoReply.CheckedChanged += (_, _) =>
        {
            if (!autoReply.Checked) { pending?.Cancel(); return; }
            if (audio?.ActivePid is not > 0 || !Reply.Person(recipient.Text) || !Reply.Safe(response.Text))
            {
                autoReply.Checked = false;
                MessageBox.Show("Hãy bắt đầu nghe Zoom, nhập đúng tên người nhận và câu ngắn, không cam kết thay bạn.");
            }
        };
        testChat.Click += async (_, _) =>
        {
            if (audio?.ActivePid is not > 0) { MessageBox.Show("Cần bắt đầu nghe Zoom trước."); return; }
            ResetReply();
            if (MessageBox.Show(this, $"Gửi thật cho {recipient.Text}?\n{response.Text}", "Gửi thử",
                MessageBoxButtons.YesNo, MessageBoxIcon.Question, MessageBoxDefaultButton.Button2) == DialogResult.Yes)
                await SendReply(false);
        };

        var plan = MakePanel(calendar);
        Field(plan, "Link Zoom có số ID", link);
        Field(plan, "Ngày bắt đầu và giờ họp theo giờ máy", when);
        days.Items.AddRange(Appointment.Labels);
        Field(plan, "Lặp hằng tuần · bỏ trống để họp một lần", days);
        var remove = new Button { Text = "Xóa lịch đã chọn", AutoSize = true };
        Add(plan, Row(schedule, remove));
        Add(plan, appointments, true);
        schedule.Click += (_, _) =>
        {
            try
            {
                var at = when.Value.Date.AddHours(when.Value.Hour).AddMinutes(when.Value.Minute);
                var item = new Appointment(Meeting.ZoomLink(link.Text).AbsoluteUri, at,
                    days.CheckedIndices.Cast<int>().Select(i => (DayOfWeek)i).ToArray());
                var now = DateTime.Now;
                var next = item.Next(at > now ? at : now) ?? throw new ArgumentException("Chọn giờ trong tương lai.");
                if (Calendar.Any(a => a.At == next.At && a.Link == next.Link))
                    throw new ArgumentException("Đã có lịch này.");
                SaveCalendar(Calendar.Append(next));
                link.Clear();
            }
            catch (Exception e) { MessageBox.Show(e.Message); }
        };
        remove.Click += (_, _) =>
        {
            if (appointments.SelectedItem is Appointment selected)
                try { SaveCalendar(Calendar.Where(a => a != selected)); }
                catch (Exception e) { MessageBox.Show(e.Message); }
        };
        try
        {
            if (File.Exists(calendarPath))
            {
                var bytes = ProtectedData.Unprotect(File.ReadAllBytes(calendarPath), null, DataProtectionScope.CurrentUser);
                foreach (var item in JsonSerializer.Deserialize<Appointment[]>(bytes) ?? [])
                {
                    _ = item.ToString();
                    appointments.Items.Add(item);
                }
            }
        }
        catch (Exception e)
        {
            schedule.Enabled = remove.Enabled = false;
            MessageBox.Show("Không đọc được lịch. Đã khóa thay đổi lịch. " + e.Message);
        }
    }

    IEnumerable<Appointment> Calendar => appointments.Items.Cast<Appointment>();

    void SaveCalendar(IEnumerable<Appointment> items)
    {
        var values = items.OrderBy(a => a.At).ToArray();
        Directory.CreateDirectory(Path.GetDirectoryName(calendarPath)!);
        var bytes = ProtectedData.Protect(JsonSerializer.SerializeToUtf8Bytes(values), null, DataProtectionScope.CurrentUser);
        File.WriteAllBytes(calendarPath + ".tmp", bytes);
        File.Move(calendarPath + ".tmp", calendarPath, true);
        appointments.Items.Clear();
        appointments.Items.AddRange(values);
    }

    bool checking;
    void CheckCalendar()
    {
        if (checking || closing || !schedule.Enabled || appointments.Items.Count == 0) return;
        var now = DateTime.Now;
        var first = Calendar.First();
        if (now < first.At) return;
        bool missed = now > first.At.AddMinutes(20);
        if (!missed && stop != null) return;
        checking = true;
        try
        {
            var rest = Calendar.Skip(1);
            var next = first.AfterCheck(now);
            SaveCalendar(next == null ? rest : rest.Append(next));
            if (missed) { status.Text = "Đã lỡ lịch họp"; return; }
            Open(Meeting.ZoomLink(first.Link).AbsoluteUri);
            BeginMeeting();
        }
        catch (Exception e)
        {
            if (Calendar.Contains(first)) schedule.Enabled = false;
            status.Text = "Lỗi lịch họp";
            MessageBox.Show(e.Message);
        }
        finally { checking = false; }
    }

    async Task SendReply(bool automatic)
    {
        var source = audio;
        var activity = ZoomChat.LastActivity();
        if (pending != null || sending || source == null || source.ActivePid <= 0 || activity == null || stop == null) return;
        if (automatic && (!autoReply.Checked || DateTime.Now < nextReply)) return;
        using var work = CancellationTokenSource.CreateLinkedTokenSource(stop.Token);
        pending = work;
        var name = recipient.Text.Trim();
        var message = response.Text.Trim();
        try
        {
            if (automatic) await Task.Delay(TimeSpan.FromSeconds(25), work.Token);
            if (ZoomChat.LastActivity() != activity || audio != source || source.ActivePid == 0) return;
            sending = true;
            testChat.Enabled = false;
            nextReply = DateTime.Now.AddMinutes(1);
            work.CancelAfter(TimeSpan.FromSeconds(8));
            await Task.Run(() => ZoomChat.Send(source, name, message, activity.Value, work.Token));
            if (!IsDisposed && source == audio) Append($"Đã bấm Gửi trong Zoom cho {name}.", null);
        }
        catch (OperationCanceledException) { }
        catch (Exception e)
        {
            if (!IsDisposed && source == audio)
            {
                SystemSounds.Exclamation.Play();
                Append($"Chưa xác nhận gửi. Kiểm tra tin nháp trong Zoom. {e.Message}", null);
            }
        }
        finally
        {
            pending = null;
            sending = false;
            if (!IsDisposed) testChat.Enabled = true;
        }
    }
}
