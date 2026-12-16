// The benchmark protocol of spec/SPEC.md and spec/WINDOWS.md for the .NET apps (WPF, WinUI 3): configuration from the
// environment, the clock, the JSONL events and out file, and the mode flows. Each app supplies its frame clock and its
// view operations through IBenchView; every call happens on the UI thread.
using System.Diagnostics;
using System.Runtime.CompilerServices;
using System.Globalization;
using System.IO;
using System.Text;
using System.Text.Json;

namespace Bench;

public sealed class BenchConfig
{
    public string Framework = "";
    public string Mode = "interactive";
    public double WarmupS = 10, IdleS = 30, ScrollS = 10, ScrollSpeed = 4000, CooldownS = 10, UpdateS = 5, BurnMs = 0;
    public int MountReps = 10, MountPauseMs = 400, HoldMs = 300;
    public string ScreenshotPath = "screenshot.png";
    public string EventsFile = "", OutFile = "";
    public bool NoActivate;

    public static BenchConfig FromEnvironment(string framework)
    {
        static double Num(string name, double fallback)
        {
            var raw = Environment.GetEnvironmentVariable(name);
            return raw != null && double.TryParse(raw, NumberStyles.Float, CultureInfo.InvariantCulture, out var v) && double.IsFinite(v) ? v : fallback;
        }
        var c = new BenchConfig
        {
            Framework = framework,
            Mode = Environment.GetEnvironmentVariable("BENCH_MODE") is { Length: > 0 } m ? m : "interactive",
            WarmupS = Num("BENCH_WARMUP_S", 10),
            IdleS = Num("BENCH_IDLE_S", 30),
            ScrollS = Num("BENCH_SCROLL_S", 10),
            ScrollSpeed = Num("BENCH_SCROLL_SPEED", 4000),
            CooldownS = Num("BENCH_COOLDOWN_S", 10),
            UpdateS = Num("BENCH_UPDATE_S", 5),
            MountReps = Math.Max(1, (int)Num("BENCH_MOUNT_REPS", 10)),
            MountPauseMs = (int)Num("BENCH_MOUNT_PAUSE_MS", 400),
            ScreenshotPath = Environment.GetEnvironmentVariable("BENCH_SCREENSHOT_PATH") is { Length: > 0 } p ? p : "screenshot.png",
            BurnMs = Num("BENCH_BURN_MS", 0),
            HoldMs = (int)Num("BENCH_HOLD_MS", 300),
            EventsFile = Environment.GetEnvironmentVariable("BENCH_EVENTS_FILE") ?? "",
            OutFile = Environment.GetEnvironmentVariable("BENCH_OUT_FILE") ?? "",
        };
        c.NoActivate = Environment.GetEnvironmentVariable("BENCH_NO_ACTIVATE") == "1" || c.Mode == "screenshot";
        return c;
    }
}

/// <summary>QueryPerformanceCounter in nanoseconds: the clock spec/WINDOWS.md names (Node's process.hrtime.bigint() on Windows).</summary>
public static class BenchClock
{
    private static readonly long Frequency = Stopwatch.Frequency;

    public static ulong NowNs()
    {
        var t = Stopwatch.GetTimestamp();
        return (ulong)(t / Frequency) * 1_000_000_000UL + (ulong)(t % Frequency) * 1_000_000_000UL / (ulong)Frequency;
    }

    public static double NowMs() => NowNs() / 1e6;
}

public sealed class BenchEvents
{
    private readonly FileStream? _file;
    private readonly string _outFile;

    public BenchEvents(BenchConfig config)
    {
        _outFile = config.OutFile;
        if (config.EventsFile.Length > 0)
        {
            Directory.CreateDirectory(Path.GetDirectoryName(Path.GetFullPath(config.EventsFile))!);
            _file = new FileStream(config.EventsFile, FileMode.Append, FileAccess.Write, FileShare.ReadWrite);
        }
    }

    public void Emit(string name, params (string Key, object? Value)[] fields)
    {
        var ts = BenchClock.NowNs();
        var line = Json(w =>
        {
            w.WriteStartObject();
            w.WriteString("event", name);
            foreach (var (k, v) in fields) WriteValue(w, k, v);
            w.WriteNumber("ts_ns", ts);
            w.WriteEndObject();
        }) + "\n";
        var bytes = Encoding.UTF8.GetBytes(line);
        try
        {
            using var stdout = Console.OpenStandardOutput();
            stdout.Write(bytes);
        }
        catch { }
        if (_file != null)
        {
            _file.Write(bytes);
            _file.Flush(true);
        }
    }

    public void WriteOutput(params (string Key, object? Value)[] fields)
    {
        if (_outFile.Length == 0) return;
        Directory.CreateDirectory(Path.GetDirectoryName(Path.GetFullPath(_outFile))!);
        File.WriteAllText(_outFile, Json(w =>
        {
            w.WriteStartObject();
            foreach (var (k, v) in fields) WriteValue(w, k, v);
            w.WriteEndObject();
        }));
    }

    public void Close() => _file?.Dispose();

    private static string Json(Action<Utf8JsonWriter> write)
    {
        using var ms = new MemoryStream();
        using (var w = new Utf8JsonWriter(ms, new JsonWriterOptions { Encoder = System.Text.Encodings.Web.JavaScriptEncoder.UnsafeRelaxedJsonEscaping }))
        {
            write(w);
        }
        return Encoding.UTF8.GetString(ms.ToArray());
    }

    private static void WriteValue(Utf8JsonWriter w, string key, object? value)
    {
        switch (value)
        {
            case null: w.WriteNull(key); break;
            case string s: w.WriteString(key, s); break;
            case bool b: w.WriteBoolean(key, b); break;
            case int i: w.WriteNumber(key, i); break;
            case long l: w.WriteNumber(key, l); break;
            case ulong u: w.WriteNumber(key, u); break;
            case double d: w.WriteNumber(key, d); break;
            case IEnumerable<double> list:
                w.WriteStartArray(key);
                foreach (var d in list) w.WriteNumberValue(d);
                w.WriteEndArray();
                break;
            default: w.WriteString(key, value.ToString()); break;
        }
    }
}

/// <summary>What the protocol needs from an app's view. Every member is called on the UI thread.</summary>
public interface IBenchView
{
    /// <summary>Calls <paramref name="callback"/> inside the app's next frame-clock callback (CompositionTarget.Rendering).</summary>
    void OnNextFrame(Action callback);
    /// <summary>Calls <paramref name="callback"/> on the UI thread after <paramref name="milliseconds"/>.</summary>
    void After(double milliseconds, Action callback);
    /// <summary>Rows of the virtualized list that have a realized container.</summary>
    int RealizedRowCount();
    /// <summary>Whether row <paramref name="index"/> has a realized, arranged container.</summary>
    bool IsRowRealized(int index);
    double ListViewportHeight { get; }
    void ScrollListTo(double offset);
    void IncrementCounter();
    /// <summary>The Mount/Unmount 2,000 button's handler, run as its click would run it.</summary>
    void ToggleMount();
    /// <summary>Whether the overlay's laid-out rows reached 2,000 (mounted) or the overlay is gone (unmounted).</summary>
    bool MountSettled(bool mounted);
    bool IsOccluded { get; }
    void CaptureScreenshot(string path, Action<(int Width, int Height)?> done);
    void SetFrameworkLabel(string text);
    void Quit();
}

public sealed class BenchDriver(BenchConfig config, IBenchView view, BenchRow[] rows)
{
    private readonly BenchEvents _events = new(config);
    private bool _mounted;

    // Awaiting these resumes inline inside the callback that completes them (a frame-clock tick, a UI-thread timer),
    // never through a SynchronizationContext post that could run after the frame it was meant for. Awaiting a Task
    // (the phases below) resumes through the UI thread's context, which is fine between phases.
    private CallbackAwaitable NextFrame() => new(view.OnNextFrame);
    private CallbackAwaitable Sleep(double ms) => new(c => view.After(Math.Max(0, ms), c));

    public async Task Run()
    {
        try
        {
            await RunModes();
        }
        catch (Exception e)
        {
            Console.Error.WriteLine(e);
            _events.Emit("error", ("message", e.ToString()));
            _events.Close();
            view.Quit();
        }
    }

    private async Task RunModes()
    {
        view.SetFrameworkLabel(config.Framework);
        // First frame with rows: the list realized its rows, then two frame-clock ticks (the web apps' double rAF).
        while (view.RealizedRowCount() == 0) await NextFrame();
        await NextFrame();
        await NextFrame();
        _events.Emit("first_frame",
            ("framework", config.Framework),
            ("row_count", rows.Length),
            ("visible_rows", view.RealizedRowCount()),
            ("row0_title", rows[0].Title));

        switch (config.Mode)
        {
            case "interactive":
                return;
            case "startup":
                await Sleep(config.HoldMs);
                break;
            case "screenshot":
                await Sleep(450);
                (int Width, int Height)? size = null;
                await new CallbackAwaitable(c => view.CaptureScreenshot(config.ScreenshotPath, s => { size = s; c(); }));
                if (size is { } shot)
                    _events.Emit("screenshot_saved", ("path", config.ScreenshotPath), ("width", shot.Width), ("height", shot.Height));
                break;
            case "scroll":
                await Sleep(500);
                await RunScroll();
                break;
            case "lifecycle":
                await Sleep(config.WarmupS * 1000);
                _events.Emit("mem_baseline_ready");
                await Sleep(300);
                _events.Emit("idle_start");
                await Sleep(config.IdleS * 1000);
                _events.Emit("idle_end");
                await RunScroll();
                await Sleep(config.CooldownS * 1000);
                _events.Emit("mem_cooldown_ready");
                await Sleep(400);
                break;
            case "update":
                await Sleep(500);
                await RunUpdate();
                break;
            case "mount":
                await Sleep(500);
                await RunMount();
                break;
        }
        _events.Emit("done");
        _events.Close();
        view.Quit();
    }

    private async Task RunScroll()
    {
        var viewport = view.ListViewportHeight;
        var maxScroll = Math.Max(0, rows.Length * BenchData.RowHeight - viewport);
        var target = Math.Min(config.ScrollS * config.ScrollSpeed, maxScroll);
        var intervals = new List<double>();
        int frames = 0, blankFrames = 0, blankSlots = 0, prevStart = -1, prevEnd = -1;
        double start = 0, prev = 0, finalOffset = 0, duration = 0;
        var occluded = false;

        _events.Emit("scroll_start", ("target_distance", target), ("burn_ms", config.BurnMs));
        while (true)
        {
            await NextFrame();
            var now = BenchClock.NowMs();
            // Rows the previous step's offset put in view that have no container now count as blank.
            if (prevStart >= 0)
            {
                var blanks = 0;
                for (var i = prevStart; i <= prevEnd; i++)
                    if (!view.IsRowRealized(i)) blanks++;
                if (blanks > 0)
                {
                    blankFrames++;
                    blankSlots += blanks;
                }
            }
            if (start == 0)
            {
                start = now;
                prev = now;
            }
            else
            {
                intervals.Add(now - prev);
                prev = now;
            }
            frames++;
            var elapsedS = (now - start) / 1000;
            var offset = Math.Min(elapsedS * config.ScrollSpeed, target);
            finalOffset = offset;
            view.ScrollListTo(offset);
            prevStart = Math.Max(0, (int)Math.Floor(offset / BenchData.RowHeight));
            prevEnd = Math.Min(rows.Length - 1, (int)Math.Floor((offset + Math.Max(0, viewport - 1)) / BenchData.RowHeight));
            occluded |= view.IsOccluded;
            if (config.BurnMs > 0)
            {
                var until = BenchClock.NowMs() + config.BurnMs;
                while (BenchClock.NowMs() < until) { }
            }
            if (elapsedS >= config.ScrollS)
            {
                duration = BenchClock.NowMs() - start;
                break;
            }
        }
        _events.Emit("scroll_end",
            ("frames", frames), ("final_offset", finalOffset), ("target_distance", target),
            ("blank_rows_supported", true), ("blank_row_frames", blankFrames), ("total_blank_slots", blankSlots),
            ("duration_ms", duration), ("occluded", occluded));
        _events.WriteOutput(
            ("mode", config.Mode), ("framework", config.Framework), ("burn_ms", config.BurnMs),
            ("scroll_intervals_ms", intervals), ("frames", frames), ("final_offset", finalOffset),
            ("target_distance", target), ("duration_ms", duration), ("blank_rows_supported", true),
            ("blank_row_frames", blankFrames), ("total_blank_slots", blankSlots));
    }

    private async Task RunUpdate()
    {
        var intervals = new List<double>();
        double start = 0, prev = 0, duration;
        var updates = 0;
        var occluded = false;
        _events.Emit("update_start");
        while (true)
        {
            await NextFrame();
            var now = BenchClock.NowMs();
            if (start == 0)
            {
                start = now;
                prev = now;
            }
            else
            {
                intervals.Add(now - prev);
                prev = now;
            }
            view.IncrementCounter();
            updates++;
            occluded |= view.IsOccluded;
            if ((now - start) / 1000 >= config.UpdateS)
            {
                duration = BenchClock.NowMs() - start;
                break;
            }
        }
        _events.Emit("update_end", ("updates", updates), ("duration_ms", duration), ("occluded", occluded));
        _events.WriteOutput(("mode", "update"), ("framework", config.Framework), ("updates", updates),
            ("duration_ms", duration), ("update_intervals_ms", intervals));
    }

    private async Task<double> ToggleAndMeasure()
    {
        var t0 = BenchClock.NowMs();
        _mounted = !_mounted;
        view.ToggleMount();
        // The rows exist and are laid out (or are gone), then the next tick presents that frame.
        do await NextFrame(); while (!view.MountSettled(_mounted));
        await NextFrame();
        return BenchClock.NowMs() - t0;
    }

    private async Task RunMount()
    {
        var mount = new List<double>();
        var unmount = new List<double>();
        for (var i = 0; i < config.MountReps; i++)
        {
            mount.Add(await ToggleAndMeasure());
            await Sleep(config.MountPauseMs);
            unmount.Add(await ToggleAndMeasure());
            await Sleep(config.MountPauseMs);
        }
        _events.WriteOutput(("mode", "mount"), ("framework", config.Framework), ("reps", config.MountReps),
            ("mount_ms", mount), ("unmount_ms", unmount));
        _events.Emit("mount_done", ("reps", config.MountReps));
    }
}

/// <summary>Awaits a callback: the continuation runs inside it, on whatever thread calls it (the UI thread here).</summary>
public readonly struct CallbackAwaitable(Action<Action> register) : INotifyCompletion
{
    public CallbackAwaitable GetAwaiter() => this;
    public bool IsCompleted => false;
    public void OnCompleted(Action continuation) => register(continuation);
    public void GetResult() { }
}
