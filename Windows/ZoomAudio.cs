using NAudio.CoreAudioApi;
using NAudio.CoreAudioApi.Interfaces;
using NAudio.Wave;
using System.Diagnostics;
using System.Runtime.InteropServices;

// Windows SDK mmdeviceapi.h and audioclientactivationparams.h
[ComImport, Guid("72A22D78-CDE4-431D-B8CC-843A71199B6D"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
public interface IActivation
{
    void GetActivateResult(out int result, [MarshalAs(UnmanagedType.IUnknown)] out object client);
}

[ComVisible(true), Guid("41D949AB-9862-444A-80F6-C261334DA5EB"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
public interface ICompletion
{
    void ActivateCompleted(IActivation operation);
}

[ComVisible(true), ClassInterface(ClassInterfaceType.None)]
public sealed class ZoomAudio : ICompletion
{
    [StructLayout(LayoutKind.Explicit, Size = 24)]
    struct Variant
    {
        [FieldOffset(0)] public ushort Type;
        [FieldOffset(8)] public int Size;
        [FieldOffset(16)] public IntPtr Data;
    }

    [DllImport("Mmdevapi.dll", CharSet = CharSet.Unicode, ExactSpelling = true)]
    static extern int ActivateAudioInterfaceAsync(string path, ref Guid iid, ref Variant parameters,
        ICompletion callback, out IActivation operation);

    readonly TaskCompletionSource<IAudioClient> ready = new(TaskCreationOptions.RunContinuationsAsynchronously);
    public void ActivateCompleted(IActivation operation)
    {
        try
        {
            operation.GetActivateResult(out int hr, out object client);
            Marshal.ThrowExceptionForHR(hr);
            if (!ready.TrySetResult((IAudioClient)client)) Marshal.ReleaseComObject(client);
        }
        catch (Exception e) { ready.TrySetException(e); }
    }

    AudioClient Open(int pid, CancellationToken stop)
    {
        var iid = typeof(IAudioClient).GUID;
        var blob = new Variant { Type = 65, Size = 12, Data = Marshal.AllocHGlobal(12) };
        try
        {
            // Process loopback, target PID, include its child processes.
            Marshal.Copy(new[] { 1, pid, 0 }, 0, blob.Data, 3);
            Marshal.ThrowExceptionForHR(ActivateAudioInterfaceAsync(@"VAD\Process_Loopback",
                ref iid, ref blob, this, out var operation));
            try
            {
                var client = ready.Task.WaitAsync(TimeSpan.FromSeconds(10), stop).GetAwaiter().GetResult();
                return new AudioClient(client);
            }
            catch
            {
                if (!ready.TrySetCanceled() && ready.Task.IsCompletedSuccessfully)
                    Marshal.ReleaseComObject(ready.Task.Result);
                throw;
            }
            finally { GC.KeepAlive(operation); }
        }
        finally { Marshal.FreeHGlobal(blob.Data); }
    }

    // Choose the Zoom process with an active render session, including non-default headsets.
    volatile int activePid;
    volatile bool restore;
    internal int ActivePid => activePid;
    internal bool MuteAtStart { get; init; }
    internal void RestoreSound() => restore = true;

    static Process? FindZoom(out AudioSessionControl? selected)
    {
        selected = null;
        using var devices = new MMDeviceEnumerator();
        foreach (var device in devices.EnumerateAudioEndPoints(DataFlow.Render, DeviceState.Active))
        using (device)
        {
            try
            {
                var sessions = device.AudioSessionManager.Sessions;
                for (int i = 0; i < sessions.Count; i++)
                {
                    AudioSessionControl? session = null;
                    Process? candidate = null;
                    try
                    {
                        session = sessions[i];
                        if ((int)session.State != 1 || session.GetProcessID == 0) continue;
                        candidate = Process.GetProcessById((int)session.GetProcessID);
                        if (candidate.ProcessName.Equals("Zoom", StringComparison.OrdinalIgnoreCase) && !candidate.HasExited)
                        {
                            selected = session;
                            session = null;
                            var result = candidate;
                            candidate = null;
                            return result;
                        }
                    }
                    catch (Exception e) when (e is ArgumentException or InvalidOperationException
                        or System.ComponentModel.Win32Exception or COMException) { }
                    finally { candidate?.Dispose(); session?.Dispose(); }
                }
            }
            catch (COMException) { } // Headset disconnected during enumeration.
        }
        return null;
    }

    internal void Run(Phrases phrases, Action<string> status, CancellationToken stop)
    {
        status("Đang chờ Zoom phát âm thanh…");
        while (!stop.IsCancellationRequested)
        {
            using var zoom = FindZoom(out var session);
            using var volumeSession = session;
            if (zoom == null) { stop.WaitHandle.WaitOne(1000); continue; }
            try { Listen(zoom, session!, phrases, status, stop); }
            catch (OperationCanceledException) when (stop.IsCancellationRequested) { }
            return;
        }
    }

    void Listen(Process zoom, AudioSessionControl session, Phrases phrases, Action<string> status, CancellationToken stop)
    {
        int pid = zoom.Id;
        using var client = Open(pid, stop);
        client.Initialize(AudioClientShareMode.Shared,
            AudioClientStreamFlags.Loopback | AudioClientStreamFlags.AutoConvertPcm |
            AudioClientStreamFlags.SrcDefaultQuality, 2000000, 0, new WaveFormat(16000, 16, 1), Guid.Empty);
        var capture = client.AudioCaptureClient;
        client.Start();
        activePid = pid;
        using var volume = new SessionMute(() => session.SimpleAudioVolume.Mute,
            muted => session.SimpleAudioVolume.Mute = muted);
        var idle = Stopwatch.StartNew();
        var silence = Stopwatch.StartNew();
        bool receivedAudio = false;
        try
        {
            volume.Start(MuteAtStart && !restore);
            status(volume.Applied ? "Đang nghe Zoom · Đã tắt tiếng" : $"Đang nghe Zoom · PID {pid}");
            while (!stop.WaitHandle.WaitOne(15) && !zoom.HasExited)
            {
                while (capture.GetNextPacketSize() > 0 && !stop.IsCancellationRequested)
                {
                    var ptr = capture.GetBuffer(out int count, out var flags);
                    if (count == 0) break;
                    var packet = new short[count];
                    try
                    {
                        if (ptr != IntPtr.Zero && !flags.HasFlag(AudioClientBufferFlags.Silent)) Marshal.Copy(ptr, packet, 0, count);
                    }
                    finally { capture.ReleaseBuffer(count); }
                    if (packet.Any(s => s > 100 || s < -100))
                    {
                        receivedAudio = true;
                        silence.Restart();
                    }
                    phrases.Push(packet);
                    idle.Restart();
                }
                if ((restore || (!receivedAudio && silence.Elapsed.TotalSeconds >= 15)) && volume.Restore())
                    status("Đang nghe Zoom · Đã mở tiếng");
                if (idle.ElapsedMilliseconds > 600) phrases.Flush();
                if (silence.Elapsed.TotalSeconds >= 90) break;
            }
        }
        finally
        {
            activePid = 0;
            client.Stop();
        }
    }
}
