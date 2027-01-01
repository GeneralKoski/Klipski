using System.Windows;
using System.Windows.Controls;
using System.Windows.Interop;
using System.Windows.Media;

namespace Klipski;

/// Riquadro sopra ai menu che non prende il fuoco e lascia passare i clic (anteprima di immagini e snippet).
class OverlayWindow : Window
{
    public IntPtr Hwnd { get; private set; }
    protected readonly Border Frame = new() { CornerRadius = new CornerRadius(8), BorderThickness = new Thickness(1) };

    protected OverlayWindow()
    {
        WindowStyle = WindowStyle.None;
        AllowsTransparency = true;
        Background = Brushes.Transparent;
        ResizeMode = ResizeMode.NoResize;
        ShowInTaskbar = false;
        ShowActivated = false;
        Topmost = true;
        IsHitTestVisible = false;
        Content = Frame;
    }

    protected override void OnSourceInitialized(EventArgs e)
    {
        base.OnSourceInitialized(e);
        Hwnd = new WindowInteropHelper(this).Handle;
        Native.AddExStyle(Hwnd, Native.WS_EX_TOOLWINDOW | Native.WS_EX_NOACTIVATE | Native.WS_EX_TRANSPARENT | Native.WS_EX_LAYERED);
    }

    /// Posizione e misure in pixel fisici.
    protected void ShowAt(int x, int y, int width, int height, double scale)
    {
        Frame.Background = new SolidColorBrush(Theme.Dark ? Color.FromRgb(0x2B, 0x2B, 0x2B) : Color.FromRgb(0xF3, 0xF3, 0xF3));
        Frame.BorderBrush = Theme.Rule;
        Width = width / scale;
        Height = height / scale;
        if (!IsVisible) Show();
        Native.SetWindowPos(Hwnd, Native.HWND_TOPMOST, x, y, width, height, Native.SWP_NOACTIVATE);
    }
}

/// Anteprima ingrandita dell'immagine evidenziata, al centro dello schermo (come ImageMenuHighlightDelegate).
sealed class ImagePreview : OverlayWindow
{
    private readonly Image image = new() { Stretch = Stretch.Uniform };

    public ImagePreview()
    {
        RenderOptions.SetBitmapScalingMode(image, BitmapScalingMode.HighQuality);
        Frame.Padding = new Thickness(7);
        Frame.Child = image;
    }

    public void Show(ImageSource source, IntPtr near)
    {
        image.Source = source;
        var (work, scale) = Native.MonitorOf(near);
        var (width, height) = source is System.Windows.Media.Imaging.BitmapSource bitmap ? (bitmap.PixelWidth, bitmap.PixelHeight) : (source.Width, source.Height);
        // Fino al 90% del lato più corto dell'area visibile, ingrandendo al massimo 3x le immagini piccole.
        var maxSide = Math.Min(work.Width, work.Height) * 0.9;
        var factor = Math.Min(Math.Min(maxSide / Math.Max(width, 1), maxSide / Math.Max(height, 1)), 3);
        var inset = 8 * scale;
        var w = (int)(width * factor + inset * 2);
        var h = (int)(height * factor + inset * 2);
        ShowAt(work.Left + (work.Width - w) / 2, work.Top + (work.Height - h) / 2, w, h, scale);
    }
}

/// Inizio del testo, o l'immagine, dello snippet evidenziato, di fianco ai menu (come SnippetMenuDelegate).
sealed class SnippetPreview : OverlayWindow
{
    private const double LineHeight = 17, MaxLines = 14, MaxSide = 340;

    private readonly Image picture = new() { Stretch = Stretch.Uniform, StretchDirection = StretchDirection.DownOnly, MaxWidth = MaxSide, MaxHeight = MaxSide };

    private readonly TextBlock label = new()
    {
        FontFamily = Theme.Font,
        FontSize = 12,
        LineHeight = LineHeight,
        LineStackingStrategy = LineStackingStrategy.BlockLineHeight,
        TextWrapping = TextWrapping.Wrap,
        TextTrimming = TextTrimming.CharacterEllipsis,
        MaxWidth = MaxSide,
        MaxHeight = LineHeight * MaxLines
    };

    public SnippetPreview()
    {
        Frame.Padding = new Thickness(10);
    }

    /// `menus` è l'area occupata dai menu aperti, `rowTop` l'altezza della voce: tutto in pixel fisici.
    public void Show(string text, ImageSource? image, Native.RECT menus, int rowTop, IntPtr near)
    {
        Frame.Child = image == null ? label : picture;
        picture.Source = image;
        label.Text = text.Length > 2000 ? text[..2000] : text;
        label.Foreground = Theme.Ink;
        Frame.Measure(new Size(double.PositiveInfinity, double.PositiveInfinity));
        var (work, scale) = Native.MonitorOf(near);
        var width = (int)Math.Ceiling(Frame.DesiredSize.Width * scale);
        var height = (int)Math.Ceiling(Frame.DesiredSize.Height * scale);
        var gap = (int)(8 * scale);
        // A destra dei menu se c'è posto, altrimenti a sinistra: mai sopra alle voci. In arabo il contrario.
        var right = menus.Right + gap;
        var left = menus.Left - gap - width;
        var x = Loc.RightToLeft ? (left >= work.Left ? left : right) : (right + width <= work.Right ? right : left);
        ShowAt(Math.Max(x, work.Left), Math.Max(Math.Min(rowTop, work.Bottom - height), work.Top), width, height, scale);
    }
}
