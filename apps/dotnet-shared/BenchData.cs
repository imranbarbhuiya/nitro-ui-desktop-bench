// Deterministic data generator from spec/SPEC.md (32-bit unsigned arithmetic), shared by the WPF and WinUI 3 apps.
namespace Bench;

public sealed class BenchRow(int id, int colorIndex, string title, string subtitle, string time)
{
    public int Id { get; } = id;
    public int ColorIndex { get; } = colorIndex;
    public string Title { get; } = title;
    public string Subtitle { get; } = subtitle;
    public string Time { get; } = time;
}

public static class BenchData
{
    public const int RowCount = 100_000;
    public const int MountCount = 2_000;
    public const double RowHeight = 64;
    public const string ExpectedRow0Title = "Elena Meyer — Event Loop #0";

    public static readonly uint[] Palette =
    [
        0x2563EB, 0x0891B2, 0x059669, 0x16A34A,
        0xCA8A04, 0xEA580C, 0xDC2626, 0xDB2777,
        0x9333EA, 0x4F46E5, 0x0D9488, 0x475569,
    ];

    private static readonly string[] First =
        ["Aria", "Ben", "Clara", "David", "Elena", "Felix", "Grace", "Henry", "Iris", "Jack", "Maya", "Noah", "Priya", "Leo", "Sofia", "Omar"];
    private static readonly string[] Last =
        ["Patel", "Kim", "Rivera", "Chen", "Okafor", "Novak", "Silva", "Brooks", "Sato", "Meyer", "Hassan", "Lind", "Costa", "Walsh", "Park", "Diaz"];
    private static readonly string[] Topic =
    [
        "Release Notes", "Build Pipeline", "Design Tokens", "Memory Profile", "Scroll Physics", "Layout Engine", "Shader Cache", "Window State",
        "Font Metrics", "Frame Pacing", "Asset Bundle", "Thread Pool", "Event Loop", "IPC Bridge", "Text Shaping", "Menu Actions",
    ];
    private static readonly string[] Detail =
    [
        "Updated draft", "Merged branch", "Reviewed diff", "Added benchmark", "Fixed regression", "Verified capture", "Triaged issue", "Closed milestone",
        "Pinned version", "Exported trace", "Tuned buffer", "Cleaned cache", "Synced schema", "Checked layout", "Logged sample", "Tagged build",
    ];
    private static readonly string[] Channel =
    [
        "#desktop", "#rendering", "#perf", "#releases", "#design", "#infra", "#platform", "#core",
        "#qa", "#tooling", "#runtime", "#graphics", "#ui-kit", "#systems", "#triage", "#docs",
    ];

    private const uint Seed = 0x5EEDBEEF;
    private const uint Golden = 0x9E3779B9;

    private static uint Hash32(uint x)
    {
        unchecked
        {
            x = (x ^ (x >> 16)) * 0x85EBCA6B;
            x = (x ^ (x >> 13)) * 0xC2B2AE35;
            return x ^ (x >> 16);
        }
    }

    public static BenchRow[] GenerateRows(int count = RowCount)
    {
        var rows = new BenchRow[count];
        unchecked
        {
            for (var i = 0; i < count; i++)
            {
                var h1 = Hash32(Seed ^ ((uint)i * Golden));
                var h2 = Hash32(h1 + Golden);
                var hour = (h2 >> 8) % 24;
                var minute = (h2 >> 16) % 60;
                rows[i] = new BenchRow(
                    i,
                    (int)(h1 % 12),
                    $"{First[(h1 >> 4) & 15]} {Last[(h1 >> 8) & 15]} — {Topic[(h1 >> 12) & 15]} #{i}",
                    $"{Detail[h2 & 15]} in {Channel[(h2 >> 4) & 15]} · rev {(h2 >> 24) & 63}",
                    $"{hour:00}:{minute:00}");
            }
        }
        return rows;
    }

    public static string[] MountLabels()
    {
        var labels = new string[MountCount];
        for (var i = 0; i < MountCount; i++) labels[i] = $"Mounted row {i}";
        return labels;
    }
}
