using System.Windows;
using System.Windows.Controls;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Media.Imaging;

namespace Klipski;

/// Finestra "Novità di Klipski", come WhatsNewWindowController.swift: dopo un aggiornamento o da Impostazioni › Generale.
sealed class WhatsNewWindow : Window
{
    public WhatsNewWindow(List<WhatsNew.Release> releases)
    {
        Theme.Refresh();
        Title = Loc.L("Novità di Klipski");
        Icon = BitmapFrame.Create(new Uri("pack://application:,,,/Klipski;component/Klipski.ico"));
        SizeToContent = SizeToContent.WidthAndHeight;
        ResizeMode = ResizeMode.CanMinimize;
        WindowStartupLocation = WindowStartupLocation.CenterScreen;
        SetResourceReference(BackgroundProperty, "WindowFill");
        FontFamily = Theme.Font;
        FontSize = 14;
        UseLayoutRounding = true;
        FlowDirection = Loc.RightToLeft ? FlowDirection.RightToLeft : FlowDirection.LeftToRight;
        Content = BuildContent(releases);
    }

    protected override void OnSourceInitialized(EventArgs e)
    {
        base.OnSourceInitialized(e);
        Backdrop.Apply(this, new WindowInteropHelper(this).Handle, Native.DWMSBT_MAINWINDOW);
    }

    private FrameworkElement BuildContent(List<WhatsNew.Release> releases)
    {
        var title = new TextBlock { Text = Title, FontSize = 20, FontWeight = FontWeights.SemiBold, TextAlignment = TextAlignment.Center, TextWrapping = TextWrapping.Wrap };

        var notes = new StackPanel();
        foreach (var release in releases)
        {
            notes.Children.Add(new TextBlock
            {
                Text = Loc.L("Versione %@", release.Version), FontWeight = FontWeights.SemiBold,
                Margin = new Thickness(0, notes.Children.Count == 0 ? 0 : 14, 0, 6)
            });
            foreach (var item in release.Items)
            {
                var row = new DockPanel { Margin = new Thickness(0, 0, 0, 6) };
                var bullet = SettingsWindow.Subtitle("•");
                bullet.FontSize = 14;
                bullet.Width = 14;
                DockPanel.SetDock(bullet, Dock.Left);
                var text = SettingsWindow.Subtitle(item);
                text.FontSize = 14;
                text.TextWrapping = TextWrapping.Wrap;
                row.Children.Add(bullet);
                row.Children.Add(text);
                notes.Children.Add(row);
            }
        }
        var scroll = new ScrollViewer { Content = notes, MaxHeight = 380, VerticalScrollBarVisibility = ScrollBarVisibility.Hidden, Margin = new Thickness(0, 16, 0, 0) };
        // L'ombra in fondo dice che c'è altro sotto: sparisce arrivati in fondo.
        scroll.ScrollChanged += (_, _) => scroll.OpacityMask = scroll.VerticalOffset < scroll.ScrollableHeight - 1 ? Fade(scroll.ActualHeight) : null;

        var ok = new Button { Content = Loc.L("OK"), IsDefault = true, IsCancel = true, MinWidth = 140, HorizontalAlignment = HorizontalAlignment.Center, Margin = new Thickness(0, 20, 0, 0) };
        ok.SetResourceReference(StyleProperty, "AccentButton");
        ok.Click += (_, _) => Close();

        var stack = new StackPanel { Width = 460, Margin = new Thickness(28, 20, 28, 24) };
        foreach (var child in new FrameworkElement[] { title, scroll, ok }) stack.Children.Add(child);
        return stack;
    }

    private static Brush Fade(double height) => new LinearGradientBrush(new GradientStopCollection
    {
        new(Colors.Black, 0), new(Colors.Black, Math.Max(0, 1 - 36 / Math.Max(height, 1))), new(Colors.Transparent, 1)
    }, new Point(0, 0), new Point(0, 1));
}
