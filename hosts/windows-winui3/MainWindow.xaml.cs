using System.Collections.Generic;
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
        PopulateAlphabetizedModels();
        _ = _bridge.StartStdioAsync();
    }

    private void PopulateAlphabetizedModels()
    {
        var items = new List<string>
        {
            "Anthropic · Claude Opus (Latest)",
            "Anthropic · Claude Sonnet",
            "Google · Gemini Pro (Latest)",
            "Google · Nano Banana 2D/PBR",
            "Local (Ollama) · qwen3.8:27b-mlx (Latest)",
            "OpenAI · GPT-6.3 Astra (Latest)",
            "OpenAI · GPT-6.2 Astra"
        };
        ModelPicker.ItemsSource = items;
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
