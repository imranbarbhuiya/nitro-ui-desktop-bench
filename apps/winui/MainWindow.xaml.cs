using System.ComponentModel;
using System.Runtime.InteropServices.WindowsRuntime;
using Microsoft.UI;
using Microsoft.UI.Dispatching;
using Microsoft.UI.Windowing;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media;
using Microsoft.UI.Xaml.Media.Imaging;
using Windows.Graphics;
using Windows.Graphics.Imaging;
using Windows.Storage.Streams;

namespace Bench;

public static class Palette
{
    private static readonly SolidColorBrush[] Brushes = BenchData.Palette
        .Select(rgb => new SolidColorBrush(ColorHelper.FromArgb(255, (byte)(rgb >> 16), (byte)(rgb >> 8), (byte)rgb)))
        .ToArray();

    public static SolidColorBrush Brush(int index) => Brushes[index];
}

public sealed partial class HeaderModel : INotifyPropertyChanged
{
    private int _counter;
    public string CounterText => $"Counter: {_counter}";

    public void Increment()
    {
        _counter++;
        PropertyChanged?.Invoke(this, new PropertyChangedEventArgs(nameof(CounterText)));
    }

    public event PropertyChangedEventHandler? PropertyChanged;
}

public sealed partial class MainWindow : Window, IBenchView
{
    private static readonly string[] MountLabels = BenchData.MountLabels();

    public BenchRow[] Rows { get; } = BenchData.GenerateRows();
    public HeaderModel Model { get; } = new();

    private readonly BenchConfig _config = BenchConfig.FromEnvironment("winui");
    private readonly List<Action> _frameWaiters = [];
    private TimeSpan _lastRenderingTime = TimeSpan.MinValue;
    private bool _frameClockRunning;
    private readonly DispatcherQueue _queue = DispatcherQueue.GetForCurrentThread();
    private ScrollViewer? _scroller;
    private ScrollViewer? _overlay;
    private StackPanel? _overlayRows;
    private bool _started;

    public MainWindow()
    {
        InitializeComponent();
        Root.Loaded += (_, _) =>
        {
            if (_started) return;
            _started = true;
            _scroller = FindChild<ScrollViewer>(RowList);
            _ = new BenchDriver(_config, this, Rows).Run();
        };
    }

    public void ShowBench()
    {
        var appWindow = AppWindow;
        if (appWindow.Presenter is OverlappedPresenter presenter)
        {
            presenter.IsResizable = false;
            presenter.IsMaximizable = false;
        }
        // 1100 x 700 DIPs of client area at the window's display scale.
        var scale = GetDpiForWindow(WinRT.Interop.WindowNative.GetWindowHandle(this)) / 96.0;
        appWindow.ResizeClient(new SizeInt32((int)Math.Round(1100 * scale), (int)Math.Round(700 * scale)));
        var area = DisplayArea.GetFromWindowId(appWindow.Id, DisplayAreaFallback.Primary).WorkArea;
        appWindow.Move(new PointInt32(area.X + (area.Width - appWindow.Size.Width) / 2, area.Y + (area.Height - appWindow.Size.Height) / 2));
        // WinUI loads the window's content on Activate (AppWindow.Show(false) alone shows an empty window), so this app
        // activates its window even with BENCH_NO_ACTIVATE.
        Activate();
    }

    [System.Runtime.InteropServices.DllImport("user32.dll")]
    private static extern uint GetDpiForWindow(nint hwnd);

    private void OnRendering(object? sender, object e)
    {
        // Rendering can fire more than once per frame; a new RenderingTime marks a new frame.
        if (e is RenderingEventArgs args)
        {
            if (args.RenderingTime == _lastRenderingTime) return;
            _lastRenderingTime = args.RenderingTime;
        }
        var waiters = _frameWaiters.ToArray();
        _frameWaiters.Clear();
        foreach (var w in waiters) w();
        // A Rendering handler makes the compositor produce a frame every vsync, so the clock runs only while a phase
        // waits on frames (spec/WINDOWS.md); the waiters above may have asked for the next frame already.
        if (_frameWaiters.Count == 0) StopFrameClock();
    }

    private void StopFrameClock()
    {
        if (!_frameClockRunning) return;
        CompositionTarget.Rendering -= OnRendering;
        _frameClockRunning = false;
    }

    private void OnMountClick(object sender, RoutedEventArgs e) => ToggleMount();

    private static T? FindChild<T>(DependencyObject parent) where T : DependencyObject
    {
        for (var i = 0; i < VisualTreeHelper.GetChildrenCount(parent); i++)
        {
            var child = VisualTreeHelper.GetChild(parent, i);
            if (child is T found) return found;
            if (FindChild<T>(child) is { } deeper) return deeper;
        }
        return null;
    }

    // IBenchView

    public void OnNextFrame(Action callback)
    {
        _frameWaiters.Add(callback);
        if (_frameClockRunning) return;
        CompositionTarget.Rendering += OnRendering;
        _frameClockRunning = true;
    }

    public void After(double milliseconds, Action callback)
    {
        var timer = _queue.CreateTimer();
        timer.Interval = TimeSpan.FromMilliseconds(milliseconds);
        timer.IsRepeating = false;
        timer.Tick += (t, _) =>
        {
            t.Stop();
            callback();
        };
        timer.Start();
    }

    public int RealizedRowCount() => RowList.ItemsPanelRoot?.Children.Count ?? 0;

    public bool IsRowRealized(int index) => RowList.ContainerFromIndex(index) is ListViewItem { ActualHeight: > 0 };

    public double ListViewportHeight => _scroller?.ViewportHeight is > 0 and var h ? h : 644;

    public void ScrollListTo(double offset) => _scroller?.ChangeView(null, offset, null, true);

    public void IncrementCounter() => Model.Increment();

    public void ToggleMount()
    {
        if (_overlay == null)
        {
            // The 2,000 rows go into a plain StackPanel: no virtualization.
            _overlayRows = new StackPanel();
            var ink = (Brush)Root.Resources["Ink"];
            foreach (var label in MountLabels)
            {
                _overlayRows.Children.Add(new TextBlock
                {
                    Text = label,
                    Height = 28,
                    Padding = new Thickness(16, 0, 16, 0),
                    FontSize = 13,
                    Foreground = ink,
                });
            }
            _overlay = new ScrollViewer { Background = new SolidColorBrush(Colors.White), Content = _overlayRows };
            OverlayHost.Children.Add(_overlay);
            MountButton.Content = "Unmount 2,000";
        }
        else
        {
            OverlayHost.Children.Remove(_overlay);
            _overlay = null;
            _overlayRows = null;
            MountButton.Content = "Mount 2,000";
        }
    }

    public bool MountSettled(bool mounted)
    {
        if (!mounted) return _overlay == null;
        return _overlayRows is { } rows && rows.Children.Count == BenchData.MountCount && rows.ActualHeight > 0 &&
               rows.Children[^1] is FrameworkElement { ActualHeight: > 0 };
    }

    public bool IsOccluded => AppWindow.Presenter is OverlappedPresenter { State: OverlappedPresenterState.Minimized };

    public async void CaptureScreenshot(string path, Action<(int Width, int Height)?> done)
    {
        try
        {
            var bitmap = new RenderTargetBitmap();
            await bitmap.RenderAsync(Root);
            var pixels = await bitmap.GetPixelsAsync();
            Directory.CreateDirectory(Path.GetDirectoryName(Path.GetFullPath(path))!);
            using var stream = new InMemoryRandomAccessStream();
            var encoder = await BitmapEncoder.CreateAsync(BitmapEncoder.PngEncoderId, stream);
            var dpi = 96.0 * bitmap.PixelWidth / Root.ActualWidth;
            encoder.SetPixelData(BitmapPixelFormat.Bgra8, BitmapAlphaMode.Premultiplied,
                (uint)bitmap.PixelWidth, (uint)bitmap.PixelHeight, dpi, dpi, pixels.ToArray());
            await encoder.FlushAsync();
            var bytes = new byte[stream.Size];
            stream.Seek(0);
            await stream.ReadAsync(bytes.AsBuffer(), (uint)bytes.Length, InputStreamOptions.None);
            await File.WriteAllBytesAsync(path, bytes);
            done((bitmap.PixelWidth, bitmap.PixelHeight));
        }
        catch
        {
            done(null);
        }
    }

    public void SetFrameworkLabel(string text) => FrameworkBadge.Text = text;

    public void Quit() => Application.Current.Exit();
}
