using HomeSignal.Windows.Services;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Navigation;

namespace HomeSignal.Windows;

public sealed partial class ProbeHistoryPage : Page, IMonitorPage
{
    private MonitorService? _monitor;
    public ProbeHistoryPage() => InitializeComponent();
    protected override void OnNavigatedTo(NavigationEventArgs e) { _monitor = (MonitorService)e.Parameter; Refresh(); }
    public void Refresh()
    {
        if (_monitor is null) return;
        var targets = _monitor.Targets.ToDictionary(target => target.Id);
        HistoryList.ItemsSource = _monitor.Samples.TakeLast(300).Reverse().Select(sample => new SampleDisplay(
            targets.TryGetValue(sample.TargetId, out var target) ? target.Name : "Removed target",
            targets.TryGetValue(sample.TargetId, out target) ? target.Host : sample.TargetId,
            sample.Reachable ? "Reachable" : "Timed out",
            sample.LatencyMs is double ms ? $"{ms:0.0} ms" : "No response",
            sample.ObservedAt.LocalDateTime.ToString("g"))).ToArray();
    }
}
