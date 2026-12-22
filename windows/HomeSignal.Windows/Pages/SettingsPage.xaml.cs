using HomeSignal.Windows.Services;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Navigation;

namespace HomeSignal.Windows;

public sealed partial class SettingsPage : Page, IMonitorPage
{
    public SettingsPage() => InitializeComponent();
    protected override void OnNavigatedTo(NavigationEventArgs e) { }
    public void Refresh() { }
}
