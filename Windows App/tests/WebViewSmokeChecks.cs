using System;
using System.Collections.Generic;
using System.Drawing;
using System.IO;
using System.Linq;
using System.Net;
using System.Reflection;
using System.Threading;
using System.Threading.Tasks;
using System.Windows.Forms;

// Runs the unmodified shipping program on its normal STA thread.
internal static class WebViewSmokeChecks
{
    private static readonly TimeSpan Timeout = TimeSpan.FromSeconds(90);
    private static object core;
    private static Form window;
    private static int result = 1;

    [STAThread]
    private static int Main(string[] args)
    {
        if (args.Length != 3 || (args[2] != "first" && args[2] != "reopen")) return 2;
        string profile = Environment.GetEnvironmentVariable("TOOL_DRIVE_DATA_DIR");
        if (String.IsNullOrEmpty(profile) || !Path.GetFullPath(profile).StartsWith(
            Path.Combine(Path.GetTempPath(), "ToolDriveOffline.Tests."), StringComparison.OrdinalIgnoreCase))
            throw new InvalidOperationException("The native smoke fixture requires an isolated temporary profile.");
        Assembly product = Assembly.LoadFrom(Path.GetFullPath(args[0]));
        // Fail before calling Main if a build predates isolated profiles.
        Type bootstrap = product.GetType("ToolDriveOffline.DesktopBootstrap", true);
        const BindingFlags flags = BindingFlags.NonPublic | BindingFlags.Public | BindingFlags.Static;
        FieldInfo field = bootstrap.GetField("Profile", flags);
        string actual = (string)(field != null ? field.GetValue(null) : bootstrap.GetProperty("Profile", flags).GetValue(null, null));
        if (!String.Equals(Path.GetFullPath(profile), Path.GetFullPath(actual), StringComparison.OrdinalIgnoreCase))
            throw new InvalidOperationException("The application did not select the isolated profile.");

        // Automatic online update checks are out of scope for this local test.
        WebRequest.DefaultWebProxy = new WebProxy("http://127.0.0.1:1");
        string fixture = File.ReadAllText(args[1]);
        EventHandler begin = null;
        begin = async delegate
        {
            Application.Idle -= begin;
            try
            {
                await Wait(async delegate
                {
                    window = Application.OpenForms.Cast<Form>().FirstOrDefault(f => f.GetType().Name == "ArchiveWindow");
                    if (window == null) return false;
                    Control view = window.Controls.Cast<Control>().FirstOrDefault(c => c.GetType().Name == "WebView2");
                    if (view == null) return false;
                    core = view.GetType().GetProperty("CoreWebView2").GetValue(view, null);
                    if (core == null || (string)core.GetType().GetProperty("Source").GetValue(core, null) != "https://archive.tooldrive.invalid/index.html") return false;
                    return await Evaluate("document.readyState === 'complete' && !!document.querySelector('#settings-panel input[name=setting-theme-choice]')") == "true";
                }, "start the production catalog in WebView2");
                string value = await Evaluate("(" + fixture + ")('" + args[2] + "')");
                if (value != "\"passed\"") throw new InvalidOperationException("Renderer checks returned " + value);
                await Wait(() => Task.FromResult(UsesPackagedIcon("fear-inoculum")), "apply the chosen logo to the native app icon");
                if (args[2] == "first")
                {
                    await Wait(() => Task.FromResult(File.Exists(Path.Combine(profile, "saved-shows.json")) &&
                        File.Exists(Path.Combine(profile, "column-layout.json"))), "persist a favorite and a resized column");
                    CheckReviewEditor(product);
                }
                // This action is answered by the actual native Library service.
                await Evaluate("document.getElementById('show-library').click()");
                await Wait(async () => await Evaluate("document.getElementById('library-dialog').open && document.getElementById('library-status').textContent.includes('No recordings')") == "true",
                    "receive the native library response");
                Console.WriteLine("PASS native WebView2 host, bridge, local resources and appearance (" + args[2] + ")");
                result = 0;
            }
            catch (Exception error) { Console.Error.WriteLine(error); }
            finally { if (window != null) window.Close(); else Application.ExitThread(); }
        };
        Application.Idle += begin;
        using (new System.Threading.Timer(_ => { Console.Error.WriteLine("Timed out while running the Windows app smoke test."); Environment.Exit(2); },
            null, TimeSpan.FromMinutes(3), System.Threading.Timeout.InfiniteTimeSpan))
        {
            product.EntryPoint.Invoke(null, new object[] { new string[0] });
        }
        return result;
    }
    private static bool UsesPackagedIcon(string id)
    {
        var field = window.GetType().GetField("assets", BindingFlags.Instance | BindingFlags.NonPublic);
        var assets = (Dictionary<string, byte[]>)field.GetValue(window);
        using (var bytes = new MemoryStream(assets["/icons/" + id + ".ico"], false))
        using (var expectedIcon = new Icon(bytes, 32, 32))
        using (Bitmap expected = expectedIcon.ToBitmap())
        using (Bitmap actual = window.Icon.ToBitmap())
        {
            if (actual.Size != expected.Size) return false;
            for (int y = 0; y < expected.Height; y++)
                for (int x = 0; x < expected.Width; x++)
                    if (actual.GetPixel(x, y) != expected.GetPixel(x, y)) return false;
            return true;
        }
    }
    private static Task<string> Evaluate(string script)
    {
        return (Task<string>)core.GetType().GetMethod("ExecuteScriptAsync", new[] { typeof(string) }).Invoke(core, new object[] { script });
    }

    // Construct the native editor without showing its account browser or touching the public service.
    private static void CheckReviewEditor(Assembly product)
    {
        const BindingFlags instance = BindingFlags.Instance | BindingFlags.NonPublic;
        Type route = product.GetType("ToolDriveOffline.ToolDriveAccountRoute", true);
        Type form = product.GetType("ToolDriveOffline.ToolDriveAccountWindow", true);
        Type reply = product.GetType("ToolDriveOffline.ToolDriveReviewService+Result", true);
        object catalog = window.GetType().GetField("catalog", instance).GetValue(window);
        var request = new Dictionary<string, object> { { "action", "rate" }, { "showId", 2001091601 }, { "sourceId", 2790 } };
        object target = route.GetMethod("Resolve", BindingFlags.Static | BindingFlags.NonPublic)
            .Invoke(null, new object[] { catalog, request });
        using (var composer = (Form)Activator.CreateInstance(form, instance, null, new[] { target }, null))
        {
            var fields = Activator.CreateInstance(reply, true);
            reply.GetProperty("state").SetValue(fields, "ready", null);
            reply.GetProperty("account").SetValue(fields, "fixture-account", null);
            reply.GetProperty("rating").SetValue(fields, 8, null);
            reply.GetProperty("review").SetValue(fields, "My published review", null);
            var rating = (ComboBox)form.GetField("rating", instance).GetValue(composer);
            var text = (TextBox)form.GetField("review", instance).GetValue(composer);
            var save = (Button)form.GetField("save", instance).GetValue(composer);
            Action read = () => {
                form.GetMethod("ApplyRead", instance).Invoke(composer, new[] { fields });
                form.GetMethod("UpdateControls", instance).Invoke(composer, null);
            };
            read();
            if (rating.SelectedIndex != 8 || text.Text != "My published review" || save.Enabled)
                throw new InvalidOperationException("The existing review did not open in the native editor.");
            text.Text = "  ";
            if (save.Enabled) throw new InvalidOperationException("A blank review could be submitted.");
            text.Text = "My revised review";
            if (!save.Enabled) throw new InvalidOperationException("The edited review could not be saved.");
            rating.SelectedIndex = 0;
            if (save.Enabled) throw new InvalidOperationException("A rating is required.");
            rating.SelectedIndex = 9;
            form.GetMethod("OpenAccount", instance).Invoke(composer, new object[] { false });
            read();
            if (text.Text != "My revised review" || rating.SelectedIndex != 9)
                throw new InvalidOperationException("Opening the account or rechecking the service lost the draft.");
            form.GetField("uncertain", instance).SetValue(composer, true);
            text.Text = "  My revised review  ";
            reply.GetProperty("rating").SetValue(fields, 9, null);
            reply.GetProperty("review").SetValue(fields, "My revised review", null);
            read();
            if (save.Enabled || text.Text != "My revised review")
                throw new InvalidOperationException("Rechecking an acknowledged review offered a duplicate submission.");
            Console.WriteLine("PASS native review editor, existing rating/text, input validation and draft retention");
        }
    }
    private static async Task Wait(Func<Task<bool>> predicate, string operation)
    {
        var watch = System.Diagnostics.Stopwatch.StartNew();
        while (!await predicate())
        {
            if (watch.Elapsed > Timeout) throw new TimeoutException("Could not " + operation + ".");
            await Task.Delay(150);
        }
    }
}
