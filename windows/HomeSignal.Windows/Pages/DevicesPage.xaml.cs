using HomeSignal.Windows.Services;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Navigation;

namespace HomeSignal.Windows;

public sealed partial class DevicesPage : Page, IMonitorPage
{
    private MonitorService? _monitor;
    public DevicesPage() => InitializeComponent();
    protected override void OnNavigatedTo(NavigationEventArgs e) { _monitor = (MonitorService)e.Parameter; Refresh(); }

    public void Refresh()
    {
        if (_monitor is null) return;
        TargetsList.ItemsSource = _monitor.Targets.Select(target =>
        {
            var sample = _monitor.Samples.LastOrDefault(item => item.TargetId == target.Id);
            var current = sample is not null && DateTimeOffset.UtcNow - sample.ObservedAt < TimeSpan.FromSeconds(30);
            var status = sample is null ? "No sample" : !current ? "Stale" : sample.Reachable ? "Reachable" : "Timed out";
            var latency = sample?.LatencyMs is double ms ? $"{ms:0.0} ms" : "—";
            return new TargetDisplay(target.Id, target.Name, target.Host, status, latency,
                sample?.ObservedAt.LocalDateTime.ToString("t") ?? "");
        }).ToArray();
    }

    private async void OnAddTarget(object sender, RoutedEventArgs e)
    {
        if (_monitor is null) return;
        var name = new TextBox { Header = "Name", PlaceholderText = "e.g. Work laptop" };
        var host = new TextBox { Header = "Host or IP address", PlaceholderText = "e.g. 192.168.0.25" };
        var fields = new StackPanel { Spacing = 12 };
        fields.Children.Add(name); fields.Children.Add(host);
        var dialog = new ContentDialog
        {
            Title = "Add Network Target",
            Content = fields,
            PrimaryButtonText = "Add Target",
            CloseButtonText = "Cancel",
            DefaultButton = ContentDialogButton.Primary,
            XamlRoot = XamlRoot
        };
        if (await dialog.ShowAsync() != ContentDialogResult.Primary) return;
        try
        {
            _monitor.AddTarget(name.Text, host.Text);
            Refresh();
        }
        catch (ArgumentException error)
        {
            var errorDialog = new ContentDialog { Title = "Unable to Add Target", Content = error.Message, CloseButtonText = "OK", XamlRoot = XamlRoot };
            await errorDialog.ShowAsync();
        }
    }

    private async void OnRemoveTarget(object sender, RoutedEventArgs e)
    {
        if (_monitor is null || sender is not Button { Tag: string id }) return;
        var target = _monitor.Targets.FirstOrDefault(item => item.Id == id);
        if (target is null) return;
        var dialog = new ContentDialog
        {
            Title = "Remove Target?",
            Content = $"Remove {target.Name} and its stored samples from this PC?",
            PrimaryButtonText = "Remove Target and History",
            CloseButtonText = "Cancel",
            DefaultButton = ContentDialogButton.Close,
            XamlRoot = XamlRoot
        };
        if (await dialog.ShowAsync() == ContentDialogResult.Primary)
        {
            _monitor.RemoveTarget(id);
            Refresh();
        }
    }
}
