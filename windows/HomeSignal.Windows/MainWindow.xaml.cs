using Microsoft.UI.Dispatching;
using Microsoft.UI;
using Microsoft.UI.Windowing;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using HomeSignal.Windows.Services;
using Windows.UI;
using WinRT.Interop;

namespace HomeSignal.Windows;

public sealed partial class MainWindow : Window
{
    private readonly MonitorService _monitor = new();
    private readonly DispatcherQueueTimer _timer;

    public MainWindow()
    {
        InitializeComponent();
        Title = "HomeSignal";
        var windowId = Win32Interop.GetWindowIdFromWindow(WindowNative.GetWindowHandle(this));
        AppWindow.GetFromWindowId(windowId).SetIcon(Path.Combine(AppContext.BaseDirectory, "Assets", "HomeSignal.ico"));
        _monitor.Updated += OnMonitorUpdated;
        NavView.SelectedItem = NavView.MenuItems.OfType<NavigationViewItem>().First();
        Navigate("Dashboard");
        _timer = DispatcherQueue.GetForCurrentThread().CreateTimer();
        _timer.Interval = TimeSpan.FromSeconds(10);
        _timer.IsRepeating = true;
        _timer.Tick += async (_, _) => await ProbeAndRefreshAsync();
        _ = ProbeAndRefreshAsync();
    }

    private void OnNavigationChanged(NavigationView sender, NavigationViewSelectionChangedEventArgs args)
    {
        if (args.IsSettingsSelected) { Navigate("Settings"); return; }
        if (args.SelectedItem is NavigationViewItem item) Navigate(item.Tag?.ToString() ?? "Dashboard");
    }

    private void Navigate(string page)
    {
        var type = page switch
        {
            "History" => typeof(ProbeHistoryPage),
            "Devices" => typeof(DevicesPage),
            "Settings" => typeof(SettingsPage),
            _ => typeof(DashboardPage)
        };
        if (RootFrame.CurrentSourcePageType != type) RootFrame.Navigate(type, _monitor);
        else if (RootFrame.Content is IMonitorPage current) current.Refresh();
    }

    private async Task ProbeAndRefreshAsync()
    {
        await _monitor.ProbeNowAsync();
        if (RootFrame.Content is IMonitorPage page) page.Refresh();
        OnMonitorUpdated();
        if (!_timer.IsRunning) _timer.Start();
    }

    private void OnMonitorUpdated()
    {
        ProbeStatus.Text = _monitor.Message;
        ProbeLamp.Fill = _monitor.Health switch
        {
            "Healthy" => new Microsoft.UI.Xaml.Media.SolidColorBrush(Color.FromArgb(255, 35, 155, 90)),
            "Down" => new Microsoft.UI.Xaml.Media.SolidColorBrush(Color.FromArgb(255, 205, 60, 60)),
            _ => new Microsoft.UI.Xaml.Media.SolidColorBrush(Color.FromArgb(255, 210, 150, 35))
        };
    }
}
