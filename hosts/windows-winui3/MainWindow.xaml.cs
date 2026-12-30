using System.Collections.Generic;
using System.Linq;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;

namespace FerroDesigner.WinUI;

public sealed partial class MainWindow : Window
{
    private readonly FerroCoreBridge _bridge = new();
    private readonly StorageAndConnectorsClient _storage = new();
    private string _activeScreen = "asset-forge";

    public MainWindow()
    {
        InitializeComponent();
        _ = LoadLiveHarnessesAsync();
        _ = _bridge.StartStdioAsync();
    }

    private async System.Threading.Tasks.Task LoadLiveHarnessesAsync()
    {
        var discovered = await FerroCoreBridge.DiscoverLiveModelsAsync();
        var items = discovered.Count > 0
            ? discovered.Select(m => m.Label).ToList()
            : new List<string> { "No harness detected" };
        ModelPicker.ItemsSource = items;
        ModelPicker.SelectedIndex = 0;
    }

    private async void OnNavClick(object sender, RoutedEventArgs e)
    {
        if (sender is Button btn && btn.Tag is string screen)
        {
            _activeScreen = screen;
            await _bridge.SendCommandAsync(new Dictionary<string, string>
            {
                ["op"] = "nav",
                ["screen"] = screen
            });
            ThemeStatusText.Text = $"{screen} · {_storage.AvailableProviders().Count} storage providers";
        }
    }

    private async void OnSendPromptClick(object sender, RoutedEventArgs e)
    {
        var prompt = AssistantInput.Text?.Trim() ?? string.Empty;
        if (string.IsNullOrEmpty(prompt)) return;
        AssistantInput.Text = string.Empty;
        await _bridge.SendCommandAsync(new Dictionary<string, string>
        {
            ["op"] = "forge_stage",
            ["stage"] = _activeScreen == "asset-forge" ? "live_geometry" : "spatial_scaffold"
        });
    }
}
