using System.Windows;
using System.Windows.Controls;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Media.Imaging;

namespace Klipski;

/// Finestra del primo avvio, come WelcomeWindowController.swift: dice dove trovare Klipski e raccoglie
/// scorciatoia e avvio al login. Su Windows l'incolla automatico non ha permessi da chiedere.
sealed class WelcomeWindow : Window
{
    private readonly HotKeyRecorder recorder = new();

    public WelcomeWindow(AppController app)
    {
        Theme.Refresh();
        Title = Loc.L("Benvenuto in Klipski");
        Icon = BitmapFrame.Create(new Uri("pack://application:,,,/Klipski;component/Klipski.ico"));
        SizeToContent = SizeToContent.WidthAndHeight;
        ResizeMode = ResizeMode.CanMinimize;
        WindowStartupLocation = WindowStartupLocation.CenterScreen;
        SetResourceReference(BackgroundProperty, "WindowFill");
        FontFamily = Theme.Font;
        FontSize = 14;
        UseLayoutRounding = true;
        FlowDirection = Loc.RightToLeft ? FlowDirection.RightToLeft : FlowDirection.LeftToRight;
        Content = BuildContent(app);
        Closed += (_, _) => recorder.Stop();
    }

    protected override void OnSourceInitialized(EventArgs e)
    {
        base.OnSourceInitialized(e);
        Backdrop.Apply(this, new WindowInteropHelper(this).Handle, Native.DWMSBT_MAINWINDOW);
    }

    private FrameworkElement BuildContent(AppController app)
    {
        // Il fotogramma più grande del .ico: quello scelto da solo è il primo, piccolo e sgranato.
        var frames = BitmapDecoder.Create(new Uri("pack://application:,,,/Klipski;component/Klipski.ico"), BitmapCreateOptions.None, BitmapCacheOption.OnLoad).Frames;
        var icon = new Image { Source = frames.MaxBy(f => f.PixelWidth), Width = 72, Height = 72 };
        // L'icona non va specchiata con l'arabo.
        icon.FlowDirection = FlowDirection.LeftToRight;
        RenderOptions.SetBitmapScalingMode(icon, BitmapScalingMode.HighQuality);

        var title = new TextBlock
        {
            Text = Title, FontSize = 20, FontWeight = FontWeights.SemiBold, TextAlignment = TextAlignment.Center,
            TextWrapping = TextWrapping.Wrap, Margin = new Thickness(0, 12, 0, 0)
        };
        var intro = SettingsWindow.Subtitle(Loc.L("Klipski sta vicino all'orologio: se non vedi la K, clicca sulla freccia ^ per mostrare le icone nascoste."));
        intro.FontSize = 13;
        intro.TextWrapping = TextWrapping.Wrap;
        intro.TextAlignment = TextAlignment.Center;
        intro.Margin = new Thickness(0, 6, 0, 20);

        var options = SettingsWindow.Group(null,
            SettingsWindow.HotKeyRow(app, recorder),
            SettingsWindow.Row(Loc.L("Avvia al login"), null, SettingsWindow.Switch(LoginItem.IsEnabled, LoginItem.SetEnabled)));

        var start = new Button { Content = Loc.L("Inizia"), IsDefault = true, MinWidth = 140, HorizontalAlignment = HorizontalAlignment.Center, Margin = new Thickness(0, 20, 0, 0) };
        start.SetResourceReference(StyleProperty, "AccentButton");
        start.Click += (_, _) => Close();

        var stack = new StackPanel { Width = 460, Margin = new Thickness(28, 20, 28, 24) };
        foreach (var child in new FrameworkElement[] { icon, title, intro, options, start }) stack.Children.Add(child);
        return stack;
    }
}
