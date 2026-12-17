using System.ComponentModel;
using System.Globalization;
using System.IO;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Data;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Threading;

namespace Bench;

public sealed class PaletteBrushConverter : IValueConverter
{
    private static readonly SolidColorBrush[] Brushes = BenchData.Palette.Select(rgb =>
    {
        var brush = new SolidColorBrush(Color.FromRgb((byte)(rgb >> 16), (byte)(rgb >> 8), (byte)rgb));
        brush.Freeze();
        return brush;
    }).ToArray();

    public object Convert(object value, Type targetType, object parameter, CultureInfo culture) => Brushes[(int)value];
    public object ConvertBack(object value, Type targetType, object parameter, CultureInfo culture) => throw new NotSupportedException();
}

public sealed class HeaderModel : INotifyPropertyChanged
{
    private int _counter;
    public int Counter
    {
        get => _counter;
        set
        {
            _counter = value;
            PropertyChanged?.Invoke(this, new PropertyChangedEventArgs(nameof(Counter)));
        }
    }
    public event PropertyChangedEventHandler? PropertyChanged;
}

public partial class MainWindow : Window, IBenchView
{
    private static readonly BenchRow[] Rows = BenchData.GenerateRows();
    private static readonly string[] MountLabels = BenchData.MountLabels();

    private readonly BenchConfig _config = BenchConfig.FromEnvironment("wpf");
    private readonly HeaderModel _model = new();
    private readonly List<Action> _frameWaiters = [];
    private TimeSpan _lastRenderingTime = TimeSpan.MinValue;
    private bool _frameClockRunning;
    private ScrollViewer? _scroller;
    private VirtualizingStackPanel? _rowPanel;
    private ScrollViewer? _overlay;
    private StackPanel? _overlayRows;

    public MainWindow()
    {
        InitializeComponent();
        DataContext = _model;
        if (_config.NoActivate) ShowActivated = false;
        RowList.ItemsSource = Rows;
        Loaded += (_, _) =>
        {
            _scroller = FindChild<ScrollViewer>(RowList);
            _ = new BenchDriver(_config, this, Rows).Run();
        };
    }

    // CompositionTarget.Rendering can fire more than once per frame; a new RenderingTime marks a new frame.
    private void OnRendering(object? sender, EventArgs e)
    {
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
        var timer = new DispatcherTimer(DispatcherPriority.Normal) { Interval = TimeSpan.FromMilliseconds(milliseconds) };
        timer.Tick += (_, _) =>
        {
            timer.Stop();
            callback();
        };
        timer.Start();
    }

    public int RealizedRowCount()
    {
        _rowPanel ??= FindChild<VirtualizingStackPanel>(RowList);
        return _rowPanel?.Children.Count ?? 0;
    }

    public bool IsRowRealized(int index) =>
        RowList.ItemContainerGenerator.ContainerFromIndex(index) is ListBoxItem { IsArrangeValid: true, ActualHeight: > 0 };

    public double ListViewportHeight => _scroller?.ViewportHeight ?? 644;

    public void ScrollListTo(double offset) => _scroller?.ScrollToVerticalOffset(offset);

    public void IncrementCounter() => _model.Counter++;

    public void ToggleMount()
    {
        if (_overlay == null)
        {
            // The 2,000 rows go into a plain StackPanel: no virtualization.
            _overlayRows = new StackPanel();
            foreach (var label in MountLabels)
            {
                _overlayRows.Children.Add(new TextBlock
                {
                    Text = label,
                    Height = 28,
                    Padding = new Thickness(16, 0, 16, 0),
                    FontSize = 13,
                    Foreground = (Brush)Resources["Ink"],
                });
            }
            _overlay = new ScrollViewer { Background = System.Windows.Media.Brushes.White, Content = _overlayRows };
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
        return _overlayRows is { IsArrangeValid: true } rows && rows.Children.Count == BenchData.MountCount &&
               rows.Children[^1] is FrameworkElement { ActualHeight: > 0 };
    }

    public bool IsOccluded => WindowState == WindowState.Minimized;

    public void CaptureScreenshot(string path, Action<(int Width, int Height)?> done)
    {
        var dpi = VisualTreeHelper.GetDpi(Root);
        var bitmap = new RenderTargetBitmap(
            (int)Math.Round(Root.ActualWidth * dpi.DpiScaleX), (int)Math.Round(Root.ActualHeight * dpi.DpiScaleY),
            dpi.PixelsPerInchX, dpi.PixelsPerInchY, PixelFormats.Pbgra32);
        bitmap.Render(Root);
        var encoder = new PngBitmapEncoder();
        encoder.Frames.Add(BitmapFrame.Create(bitmap));
        Directory.CreateDirectory(Path.GetDirectoryName(Path.GetFullPath(path))!);
        using (var file = File.Create(path)) encoder.Save(file);
        done((bitmap.PixelWidth, bitmap.PixelHeight));
    }

    public void SetFrameworkLabel(string text) => FrameworkBadge.Text = text;

    public void Quit() => Application.Current.Shutdown();
}
