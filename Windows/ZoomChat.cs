using System.Runtime.InteropServices;
using System.Windows.Automation;
using Element = System.Windows.Automation.AutomationElement;

static class ZoomChat
{
    [StructLayout(LayoutKind.Sequential)]
    struct LastInput { public uint Size, Time; }
    [DllImport("user32.dll")]
    static extern bool GetLastInputInfo(ref LastInput info);

    public static uint? LastActivity()
    {
        var info = new LastInput { Size = (uint)Marshal.SizeOf<LastInput>() };
        return GetLastInputInfo(ref info) ? info.Time : null;
    }

    record Composer(Element Recipient, Element Input, Element Send)
    {
        public ValuePattern Editor => (ValuePattern)Input.GetCurrentPattern(ValuePattern.Pattern);

        public void Check(int pid, string person, string draft)
        {
            foreach (var element in new[] { Recipient, Input, Send })
                if (element.Current.ProcessId != pid || element.Current.IsOffscreen)
                    throw new InvalidOperationException("Khung chat Zoom đã thay đổi.");
            if (!Reply.PrivateTarget(Recipient.Current.Name, person))
                throw new InvalidOperationException("Không xác nhận được người nhận riêng.");
            if (Editor.Current.IsReadOnly || Editor.Current.Value != draft)
                throw new InvalidOperationException("Ô chat đang có nội dung khác hoặc không cho nhập.");
        }
    }

    static Composer Locate(int pid, string person)
    {
        var roots = Element.RootElement.FindAll(TreeScope.Children,
            new PropertyCondition(Element.ProcessIdProperty, pid));
        var found = new List<Composer>();
        foreach (Element root in roots)
        {
            if (root.Current.IsOffscreen) continue;
            var controls = root.FindAll(TreeScope.Descendants, new OrCondition(
                new PropertyCondition(Element.ControlTypeProperty, ControlType.Edit),
                new PropertyCondition(Element.ControlTypeProperty, ControlType.Document),
                new PropertyCondition(Element.ControlTypeProperty, ControlType.Button),
                new PropertyCondition(Element.ControlTypeProperty, ControlType.ComboBox)))
                .Cast<Element>().Where(e => e.Current.ProcessId == pid && !e.Current.IsOffscreen &&
                    !e.Current.BoundingRectangle.IsEmpty).ToArray();
            foreach (var input in controls.Where(e => e.Current.ControlType == ControlType.Edit ||
                         e.Current.ControlType == ControlType.Document))
            {
                if (!input.TryGetCurrentPattern(ValuePattern.Pattern, out _)) continue;
                var box = input.Current.BoundingRectangle;
                var nearby = controls.Where(e =>
                {
                    var rect = e.Current.BoundingRectangle;
                    return rect.Left <= box.Right + 100 && rect.Right >= box.Left - 100 &&
                           rect.Top <= box.Bottom + 110 && rect.Bottom >= box.Top - 110;
                }).ToArray();
                var targets = nearby.Where(e => (e.Current.ControlType == ControlType.ComboBox ||
                    e.Current.ControlType == ControlType.Button) && e.Current.BoundingRectangle.Top <= box.Top &&
                    Reply.PrivateTarget(e.Current.Name, person)).ToArray();
                var send = nearby.Where(e => e.Current.ControlType == ControlType.Button &&
                    e.Current.Name.Trim() is "Send" or "Gửi" or "Send message" or "Gửi tin nhắn").ToArray();
                if (targets.Length == 1 && send.Length == 1)
                    found.Add(new Composer(targets[0], input, send[0]));
            }
        }
        if (found.Count != 1)
            throw new InvalidOperationException("Mở chat riêng Zoom và chọn đúng người nhận. Không xác định được duy nhất một ô chat riêng và nút Gửi.");
        return found[0];
    }

    internal static void Send(ZoomAudio audio, string name, string text, uint activity, CancellationToken token)
    {
        var pid = audio.ActivePid;
        void Verify()
        {
            token.ThrowIfCancellationRequested();
            if (pid <= 0 || pid != audio.ActivePid || activity != LastActivity())
                throw new InvalidOperationException("Zoom đã dừng hoặc có thao tác trên máy.");
        }
        if (!Reply.Person(name) || !Reply.Safe(text)) throw new ArgumentException("Kiểm tra tên và câu trả lời.");
        Verify();
        var initial = Locate(pid, name);
        initial.Check(pid, name, "");
        Verify();
        initial.Editor.SetValue(text);
        // Re-read the live controls after Zoom updates. Never use global keys or the clipboard.
        if (token.WaitHandle.WaitOne(300)) token.ThrowIfCancellationRequested();
        var final = Locate(pid, name);
        if (!Automation.Compare(initial.Recipient, final.Recipient) || !Automation.Compare(initial.Input, final.Input)
            || !Automation.Compare(initial.Send, final.Send))
            throw new InvalidOperationException("Zoom đã thay đổi khung chat. Hãy kiểm tra tin nháp.");
        var invoke = (InvokePattern)final.Send.GetCurrentPattern(InvokePattern.Pattern);
        final.Check(pid, name, text);
        Verify();
        invoke.Invoke();
    }
}
