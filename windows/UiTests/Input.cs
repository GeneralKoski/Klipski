using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Media.Imaging;
using System.Windows.Threading;

namespace Klipski;

/// Tastiera e mouse simulati a livello di sistema, e foto dello schermo.
static class Input
{
    [DllImport("user32.dll")] private static extern void keybd_event(byte vk, byte scan, uint flags, UIntPtr extra);
    [DllImport("user32.dll")] private static extern void mouse_event(uint flags, int x, int y, uint data, UIntPtr extra);
    [DllImport("user32.dll")] private static extern bool SetCursorPos(int x, int y);
    [DllImport("user32.dll")] private static extern IntPtr GetWindow(IntPtr window, uint command);
    [DllImport("user32.dll")] private static extern IntPtr GetDC(IntPtr window);
    [DllImport("user32.dll")] private static extern int ReleaseDC(IntPtr window, IntPtr dc);
    [DllImport("user32.dll")] private static extern int GetSystemMetrics(int index);
    [DllImport("gdi32.dll")] private static extern IntPtr CreateCompatibleDC(IntPtr dc);
    [DllImport("gdi32.dll")] private static extern IntPtr CreateCompatibleBitmap(IntPtr dc, int width, int height);
    [DllImport("gdi32.dll")] private static extern IntPtr SelectObject(IntPtr dc, IntPtr item);
    [DllImport("gdi32.dll")] private static extern bool BitBlt(IntPtr target, int x, int y, int width, int height, IntPtr source, int sourceX, int sourceY, uint operation);
    [DllImport("gdi32.dll")] private static extern bool DeleteObject(IntPtr item);
    [DllImport("gdi32.dll")] private static extern bool DeleteDC(IntPtr dc);

    private const uint KeyUp = 2, Extended = 1, LeftDown = 2, LeftUp = 4, RightDown = 8, RightUp = 16, MoveFlag = 1;

    public static async Task Press(params Key[] keys)
    {
        foreach (var key in keys)
        {
            var vk = (byte)KeyInterop.VirtualKeyFromKey(key);
            var extended = key is Key.Left or Key.Right or Key.Up or Key.Down or Key.Delete or Key.Home or Key.End ? Extended : 0;
            keybd_event(vk, 0, extended, UIntPtr.Zero);
            keybd_event(vk, 0, extended | KeyUp, UIntPtr.Zero);
            await Task.Delay(220);
            // Su una macchina lenta la finestra può non essere ancora disegnata: il tasto dopo parte solo quando la UI è ferma.
            await Application.Current.Dispatcher.InvokeAsync(() => { }, DispatcherPriority.ApplicationIdle);
        }
    }

    public static async Task Ctrl(Key key)
    {
        keybd_event(0x11, 0, 0, UIntPtr.Zero);
        await Press(key);
        keybd_event(0x11, 0, KeyUp, UIntPtr.Zero);
        await Task.Delay(200);
    }

    public static Task Type(string letters) => Press(letters.Select(c => (Key)Enum.Parse(typeof(Key), char.ToUpperInvariant(c).ToString())).ToArray());

    public static async Task MoveTo(Point point)
    {
        SetCursorPos((int)point.X, (int)point.Y);
        mouse_event(MoveFlag, 1, 0, 0, UIntPtr.Zero);
        mouse_event(MoveFlag, -1, 0, 0, UIntPtr.Zero);
        await Task.Delay(60);
    }

    public static async Task Click(Point point, bool right = false, int times = 1)
    {
        await MoveTo(point);
        for (var i = 0; i < times; i++)
        {
            mouse_event(right ? RightDown : LeftDown, 0, 0, 0, UIntPtr.Zero);
            mouse_event(right ? RightUp : LeftUp, 0, 0, 0, UIntPtr.Zero);
        }
        await Task.Delay(450);
    }

    /// Trascina a passi; `atEnd` gira con il pulsante ancora premuto. Il trascinamento blocca il thread della UI
    /// in un ciclo suo, quindi i passi partono da un altro thread.
    public static async Task Drag(Point from, Point to, Action? atEnd = null)
    {
        await Task.Run(async () =>
        {
            await MoveTo(from);
            mouse_event(LeftDown, 0, 0, 0, UIntPtr.Zero);
            await Task.Delay(150);
            for (var i = 1; i <= 12; i++)
            {
                await MoveTo(new Point(from.X + (to.X - from.X) * i / 12, from.Y + (to.Y - from.Y) * i / 12));
            }
            await Task.Delay(250);
            atEnd?.Invoke();
            mouse_event(LeftUp, 0, 0, 0, UIntPtr.Zero);
        });
        await Task.Delay(500);
    }

    /// Vero se la prima finestra sta davanti alla seconda.
    public static bool IsAbove(IntPtr front, IntPtr back)
    {
        const uint next = 2;
        for (var window = GetWindow(front, next); window != IntPtr.Zero; window = GetWindow(window, next))
            if (window == back) return true;
        return false;
    }

    public static void Screenshot(string path)
    {
        var (width, height) = (GetSystemMetrics(0), GetSystemMetrics(1));
        var screen = GetDC(IntPtr.Zero);
        var dc = CreateCompatibleDC(screen);
        var bitmap = CreateCompatibleBitmap(screen, width, height);
        var previous = SelectObject(dc, bitmap);
        BitBlt(dc, 0, 0, width, height, screen, 0, 0, 0x00CC0020 | 0x40000000);
        SelectObject(dc, previous);
        var encoder = new PngBitmapEncoder();
        encoder.Frames.Add(BitmapFrame.Create(Imaging.CreateBitmapSourceFromHBitmap(bitmap, IntPtr.Zero, Int32Rect.Empty, BitmapSizeOptions.FromEmptyOptions())));
        using (var file = File.Create(path)) encoder.Save(file);
        DeleteObject(bitmap);
        DeleteDC(dc);
        ReleaseDC(IntPtr.Zero, screen);
    }
}
