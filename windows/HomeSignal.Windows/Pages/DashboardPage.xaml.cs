using HomeSignal.Windows.Services;
using Microsoft.UI;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media;
using Microsoft.UI.Xaml.Navigation;
using Microsoft.UI.Xaml.Shapes;
using Microsoft.UI.Xaml.Shapes;
using Windows.Foundation;

namespace HomeSignal.Windows;

public sealed partial class DashboardPage : Page, IMonitorPage
{
    private MonitorService? _monitor;
    public DashboardPage() => InitializeComponent();
    protected override void OnNavigatedTo(NavigationEventArgs e) { _monitor = (MonitorService)e.Parameter; Refresh(); }

    public void Refresh()
    {
        if (_monitor is null) return;
        HealthValue.Text = _monitor.Health;
        LatencyValue.Text = _monitor.MainLatency;
        LastProbeValue.Text = _monitor.LastProbe?.LocalDateTime.ToString("t") ?? "Waiting";
        TargetsList.ItemsSource = _monitor.Targets.Select(target =>
        {
            var sample = _monitor.Samples.LastOrDefault(item => item.TargetId == target.Id);
            var current = sample is not null && DateTimeOffset.UtcNow - sample.ObservedAt < TimeSpan.FromSeconds(30);
            var status = sample is null ? "No sample" : !current ? "Stale" : sample.Reachable ? "Reachable" : "Timed out";
            var latency = sample?.LatencyMs is double ms ? $"{ms:0.0} ms" : "—";
            return new TargetDisplay(target.Id, target.Name, target.Host, status, latency,
                sample?.ObservedAt.LocalDateTime.ToString("t") ?? "");
        }).ToArray();
        DrawChart();
    }

    private void OnPlotSizeChanged(object sender, SizeChangedEventArgs e) => DrawChart();

    private async void OnProbeNow(object sender, Microsoft.UI.Xaml.RoutedEventArgs e)
    {
        if (_monitor is null) return;
        await _monitor.ProbeNowAsync();
        Refresh();
    }

    private void DrawChart()
    {
        if (_monitor is null || LatencyPlot.ActualWidth <= 0) return;
        LatencyPlot.Children.Clear();
        var start = DateTimeOffset.UtcNow.AddHours(-2);
        var samples = _monitor.Samples.Where(sample => sample.TargetId == "wan-cloudflare" && sample.ObservedAt >= start).ToArray();
        var values = samples.Where(sample => sample.Reachable && sample.LatencyMs.HasValue).Select(sample => sample.LatencyMs!.Value).ToArray();
        if (values.Length == 0) return;
        var min = values.Min(); var max = Math.Max(values.Max(), min + 1);
        var line = new Polyline { Stroke = new SolidColorBrush(Colors.DodgerBlue), StrokeThickness = 2.5 };
        DateTimeOffset? previousAt = null;
        foreach (var sample in samples)
        {
            var x = Math.Clamp((sample.ObservedAt - start).TotalHours / 2, 0, 1) * LatencyPlot.ActualWidth;
            if (sample.Reachable && sample.LatencyMs is double latency)
            {
                if (previousAt is DateTimeOffset previous && sample.ObservedAt - previous > TimeSpan.FromSeconds(25))
                {
                    if (line.Points.Count > 0) LatencyPlot.Children.Add(line);
                    line = new Polyline { Stroke = new SolidColorBrush(Colors.DodgerBlue), StrokeThickness = 2.5 };
                }
                var y = (1 - (latency - min) / (max - min)) * (LatencyPlot.ActualHeight - 10) + 5;
                line.Points.Add(new Point(x, y));
                previousAt = sample.ObservedAt;
            }
            else
            {
                if (line.Points.Count > 0) LatencyPlot.Children.Add(line);
                var failure = new Ellipse { Width = 6, Height = 6, Fill = new SolidColorBrush(Colors.IndianRed) };
                Canvas.SetLeft(failure, x - 3);
                Canvas.SetTop(failure, LatencyPlot.ActualHeight - 10);
                LatencyPlot.Children.Add(failure);
                previousAt = null;
                line = new Polyline { Stroke = new SolidColorBrush(Colors.DodgerBlue), StrokeThickness = 2.5 };
            }
        }
        if (line.Points.Count > 0) LatencyPlot.Children.Add(line);
    }
}
