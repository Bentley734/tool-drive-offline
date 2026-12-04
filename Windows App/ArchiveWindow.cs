using System;
using System.Collections.Generic;
using System.Drawing;
using System.Globalization;
using System.IO;
using System.IO.Compression;
using System.Linq;
using System.Net.NetworkInformation;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Threading;
using System.Threading.Tasks;
using System.Windows.Forms;
using Microsoft.Web.WebView2.Core;
using Microsoft.Web.WebView2.WinForms;
using Microsoft.Win32;

namespace ToolDriveOffline
{
    internal sealed class ArchiveWindow : Form
    {
        private const string Page = "https://archive.tooldrive.invalid/index.html";
        private readonly WebView2 view = new WebView2();
        private readonly Dictionary<string, byte[]> assets = new Dictionary<string, byte[]>(StringComparer.Ordinal);
        private readonly SavedStore saved;
        private readonly WindowsMediaService media;
        private readonly ListeningHistory history;
        private readonly string startupWarning;
        private Catalog catalog;
        private string catalogJson;
        private readonly WindowsAppUpdateFlow appUpdateFlow;
        private CancellationTokenSource catalogCheck, appCheck;
        private readonly StartupUpdateCheck startupCatalog = new StartupUpdateCheck(), startupApp = new StartupUpdateCheck();
        private readonly System.Windows.Forms.Timer updateConnectivity = new System.Windows.Forms.Timer { Interval = 5000 };
        private bool ready, closing, fullScreen, historyExportOpen;
        private Rectangle previousBounds;
        private FormWindowState previousState;
        private Icon selectedIcon;
        private ToolDriveAccountWindow accountWindow;

        internal ArchiveWindow(Catalog initialCatalog, string warning)
        {
            catalog = initialCatalog;
            catalogJson = CatalogUpdater.Serializer().Serialize(catalog);
            saved = new SavedStore(catalog.shows);
            startupWarning = warning ?? saved.Warning;
            Text = "iTool";
            ClientSize = new Size(1220, 820);
            MinimumSize = new Size(720, 510);
            StartPosition = FormStartPosition.CenterScreen;
            RestoreBoundsFromProfile();
            BackColor = view.DefaultBackgroundColor = Color.FromArgb(19, 19, 23);
            view.Dock = DockStyle.Fill;
            Controls.Add(view);
            using (Stream source = Assembly.GetExecutingAssembly().GetManifestResourceStream("Desktop.site.zip"))
            using (ZipArchive zip = new ZipArchive(source, ZipArchiveMode.Read))
                foreach (ZipArchiveEntry entry in zip.Entries)
                {
                    if (entry.Name.Length == 0) continue;
                    using (Stream stream = entry.Open())
                    using (MemoryStream buffer = new MemoryStream())
                    {
                        stream.CopyTo(buffer);
                        assets.Add("/" + entry.FullName, buffer.ToArray());
                    }
                }
            SetIcon("multicolor");
            media = new WindowsMediaService(DesktopBootstrap.Profile, () => catalogJson, Emit);
            history = new ListeningHistory(DesktopBootstrap.Profile);
            media.GetLosslessDecoder = () =>
            {
                bool arm = String.Equals(Environment.GetEnvironmentVariable("PROCESSOR_ARCHITECTURE"), "ARM64", StringComparison.OrdinalIgnoreCase)
                    || String.Equals(Environment.GetEnvironmentVariable("PROCESSOR_ARCHITEW6432"), "ARM64", StringComparison.OrdinalIgnoreCase);
                string arch = Environment.Is64BitOperatingSystem && !arm ? "x64" : "x86";
                return DesktopBootstrap.Materialize("Lossless-" + arch + ".exe", "Lossless.exe");
            };
            media.OpenOriginalFolder = (uri, sourceID) => new OriginalDownloadWindow(uri, sourceID, media).Show(this);
            appUpdateFlow = new WindowsAppUpdateFlow(AppUpdater.CheckAsync, AppUpdater.DownloadAsync,
                (release, path) => {
                    string error;
                    return AppUpdater.BeginInstall(release, path, Application.ExecutablePath, out error) ? null : error;
                });
            updateConnectivity.Tick += async delegate { await CheckLaunchUpdates(); };
            Shown += async delegate { await StartWebView(); };
            FormClosing += delegate { closing = true; updateConnectivity.Dispose(); if (catalogCheck != null) catalogCheck.Cancel(); if (appCheck != null) appCheck.Cancel(); SaveBounds(); };
            FormClosed += delegate { media.Dispose(); if (selectedIcon != null) selectedIcon.Dispose(); };
        }

        private async Task StartWebView()
        {
            try
            {
                CoreWebView2Environment environment = await CoreWebView2Environment.CreateAsync(null, Path.Combine(DesktopBootstrap.Profile, "WebView"), null);
                if (closing) return;
                await view.EnsureCoreWebView2Async(environment);
                if (closing) return;
                CoreWebView2 core = view.CoreWebView2;
                core.Settings.AreHostObjectsAllowed = false;
                core.Settings.IsStatusBarEnabled = false;
                core.Settings.IsZoomControlEnabled = false;
                core.Settings.AreBrowserAcceleratorKeysEnabled = false;
                core.Settings.AreDefaultContextMenusEnabled = false;
                core.Settings.IsBuiltInErrorPageEnabled = false;
                core.NavigationStarting += (s, e) => { e.Cancel = !IsArchivePage(e.Uri); };
                core.FrameNavigationStarting += (s, e) => { e.Cancel = true; };
                core.NewWindowRequested += (s, e) => { e.Handled = true; };
                core.PermissionRequested += (s, e) => { e.State = CoreWebView2PermissionState.Deny; };
                core.DownloadStarting += (s, e) => { e.Cancel = true; };
                core.ContainsFullScreenElementChanged += (s, e) => SetFullscreen(core.ContainsFullScreenElement);
                core.WebMessageReceived += MessageReceived;
                core.AddWebResourceRequestedFilter("*", CoreWebView2WebResourceContext.All);
                core.WebResourceRequested += ResourceRequested;
                core.Navigate(Page);
            }
            catch (Exception error)
            {
                if (closing) return;
                string message = "The archive window could not start. Install or repair Microsoft Edge WebView2 Runtime, then reopen the app.";
                if (!(error is WebView2RuntimeNotFoundException)) message += "\r\n\r\n" + error.Message;
                MessageBox.Show(this, message, Text, MessageBoxButtons.OK, MessageBoxIcon.Error);
                Close();
            }
        }

        private static bool IsArchivePage(string value)
        {
            Uri uri;
            return Uri.TryCreate(value, UriKind.Absolute, out uri) && uri.GetLeftPart(UriPartial.Path) == Page && uri.Query.Length == 0;
        }

        private static bool ReduceTransparency()
        {
            if (SystemInformation.HighContrast) return true;
            try { return Object.Equals(Registry.GetValue(@"HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize", "EnableTransparency", 1), 0); }
            catch (System.Security.SecurityException) { return false; }
        }

        private async void ResourceRequested(object sender, CoreWebView2WebResourceRequestedEventArgs e)
        {
            CoreWebView2Deferral pending = e.GetDeferral();
            try
            {
                Uri uri = new Uri(e.Request.Uri);
                string method = e.Request.Method;
                if (uri.Scheme == "https" && uri.IsDefaultPort && uri.Host == "archive.tooldrive.invalid" && (method == "GET" || method == "HEAD"))
                {
                    byte[] bytes;
                    if (assets.TryGetValue(uri.AbsolutePath, out bytes))
                    {
                        string mime = "application/octet-stream";
                        switch (Path.GetExtension(uri.AbsolutePath))
                        {
                            case ".html": mime = "text/html; charset=utf-8"; break;
                            case ".css": mime = "text/css"; break;
                            case ".js": mime = "text/javascript"; break;
                            case ".jpg": mime = "image/jpeg"; break;
                            case ".png": mime = "image/png"; break;
                            case ".ico": mime = "image/x-icon"; break;
                            case ".json": mime = "application/json"; break;
                        }
                        if (uri.AbsolutePath == "/index.html" && method == "GET")
                        {
                            string layoutWarning;
                            var initial = new { saved = saved.Ids.ToArray(), columnWidths = ColumnLayoutStore.Load(out layoutWarning), catalog = CatalogCache.LastCheckedUtc.HasValue ? catalog : null, reduceTransparency = ReduceTransparency() };
                            string html = System.Text.Encoding.UTF8.GetString(bytes);
                            const string marker = "<!--windows-initial-->";
                            if (!html.Contains(marker)) throw new InvalidDataException("The Windows catalog page is incomplete.");
                            string initialJson = CatalogUpdater.Serializer().Serialize(initial).Replace("<", "\\u003c").Replace(">", "\\u003e").Replace("\u2028", "\\u2028").Replace("\u2029", "\\u2029");
                            bytes = System.Text.Encoding.UTF8.GetBytes(html.Replace(marker, "<script>window.toolWindowsInitial=" + initialJson + ";</script>"));
                        }
                        e.Response = view.CoreWebView2.Environment.CreateWebResourceResponse(method == "HEAD" ? null : new MemoryStream(bytes, false), 200, "OK", "Content-Type: " + mime + "\r\nCache-Control: no-store\r\nX-Content-Type-Options: nosniff");
                        return;
                    }
                }
                if (uri.Scheme == "https" && uri.IsDefaultPort && uri.Host == "media.tooldrive.invalid" && !closing && IsArchivePage(view.Source.AbsoluteUri))
                {
                    string range = e.Request.Headers.Contains("Range") ? e.Request.Headers.GetHeader("Range") : null;
                    WindowsMediaResponse result = await media.OpenAsync(uri, method, range);
                    if (!closing) e.Response = view.CoreWebView2.Environment.CreateWebResourceResponse(result.Content, result.Status, result.Reason, result.Headers);
                    else if (result.Content != null) result.Content.Dispose();
                    return;
                }
                e.Response = view.CoreWebView2.Environment.CreateWebResourceResponse(null, 404, "Not Found", "");
            }
            catch (Exception) { if (!closing) e.Response = view.CoreWebView2.Environment.CreateWebResourceResponse(null, 503, "Unavailable", ""); }
            finally
            {
                try { pending.Complete(); }
                catch (InvalidOperationException) { if (!closing) throw; }
                catch (System.Runtime.InteropServices.COMException) { if (!closing) throw; }
            }
        }

        private async void MessageReceived(object sender, CoreWebView2WebMessageReceivedEventArgs e)
        {
            if (closing || !IsArchivePage(e.Source)) return;
            try
            {
                string json = e.WebMessageAsJson;
                if (json.Length > 1024 * 1024) return;
                var message = CatalogUpdater.Serializer().Deserialize<Dictionary<string, object>>(json);
                object field, body;
                if (message == null || !message.TryGetValue("channel", out field)) return;
                message.TryGetValue("body", out body);
                string channel = field as string;
                switch (channel)
                {
                    case "ready":
                        if (ready) return;
                        ready = true;
                        AppUpdater.AcknowledgeHealthyLaunch();
                        if (startupWarning != null) Notice(startupWarning);
                        EmitHistory();
                        await CheckLaunchUpdates();
                        break;
                    case "updates":
                        if (ready && body as string == "app") await UpdateApplication(false);
                        if (ready && body as string == "catalog") await UpdateCatalog(false);
                        break;
                    case "saved":
                        var list = body as System.Collections.IList;
                        if (list == null || list.Count > 50000) return;
                        var valid = new HashSet<string>(StringComparer.Ordinal);
                        foreach (object item in list)
                        {
                            long id; if (!Int64.TryParse(item as string, NumberStyles.None, CultureInfo.InvariantCulture, out id) || id < 1) return;
                            valid.Add(id.ToString(CultureInfo.InvariantCulture));
                        }
                        saved.Ids = valid; saved.Persist(); if (saved.Warning != null) Notice(saved.Warning);
                        break;
                    case "columns":
                        var columns = body as Dictionary<string, object>;
                        if (columns == null) return;
                        var widths = new Dictionary<string, int>();
                        foreach (var pair in columns) if (pair.Value is int) widths[pair.Key] = (int)pair.Value;
                        string warning; if (!ColumnLayoutStore.Save(widths, out warning)) Notice(warning);
                        break;
                    case "clipboard":
                        string text = body as string;
                        if (!String.IsNullOrEmpty(text) && text.Length <= 8192) Clipboard.SetText(text);
                        break;
                    case "toolDriveAccount":
                        if (ready) OpenToolDriveAccount(body as Dictionary<string, object>);
                        break;
                    case "appIcon": SetIcon(body as string); break;
                    case "history":
                        if (ready) HandleHistory(body as Dictionary<string, object>);
                        break;
                    case "live": case "library": case "download": case "player": case "plex":
                        var args = body as Dictionary<string, object>;
                        if (args != null) await media.HandleAsync(channel, args);
                        break;
                }
            }
            catch (OperationCanceledException) { }
            catch (Exception) { Notice("That action could not finish. Please try again."); }
        }

        private void OpenToolDriveAccount(Dictionary<string, object> body)
        {
            ToolDriveAccountRoute target = ToolDriveAccountRoute.Resolve(catalog, body);
            if (target == null) { Notice("Choose a recording from the current catalog to rate it."); return; }
            if (accountWindow == null || accountWindow.IsDisposed)
            {
                accountWindow = new ToolDriveAccountWindow(target);
                accountWindow.FormClosed += delegate { accountWindow = null; };
                accountWindow.Show(this);
            }
            else
            {
                accountWindow.SetDestination(target);
                if (accountWindow.WindowState == FormWindowState.Minimized) accountWindow.WindowState = FormWindowState.Normal;
                accountWindow.Activate();
            }
        }

        private void SetIcon(string id)
        {
            byte[] bytes;
            if (String.IsNullOrEmpty(id) || id.Length > 40 || !assets.TryGetValue("/icons/" + id + ".ico", out bytes)) return;
            using (MemoryStream stream = new MemoryStream(bytes))
            using (Icon icon = new Icon(stream, 32, 32))
            {
                Icon previous = selectedIcon;
                Icon = selectedIcon = (Icon)icon.Clone();
                if (previous != null) previous.Dispose();
            }
        }

        private async void Script(string script)
        {
            if (closing || !ready) return;
            if (InvokeRequired)
            {
                try { BeginInvoke(new Action<string>(Script), script); } catch (InvalidOperationException) { }
                return;
            }
            if (view.CoreWebView2 == null) return;
            try { await view.CoreWebView2.ExecuteScriptAsync(script); }
            catch (Exception) { /* The page may have closed during dispatch. */ }
        }
        private void Emit(string callback, object state)
        {
            Script("window[" + CatalogUpdater.Serializer().Serialize(callback) + "]?.(" + CatalogUpdater.Serializer().Serialize(state) + ")");
        }
        private void EmitHistory(string message = null, bool error = false)
        {
            Emit("itoolListeningHistoryState", history.State(message, error));
        }
        private void HandleHistory(Dictionary<string, object> body)
        {
            var action = ListeningHistory.Field(body, "action") as string;
            try
            {
                switch (action)
                {
                    case "status":
                        history.Refresh();
                        EmitHistory();
                        break;
                    case "setEnabled":
                        object enabled = ListeningHistory.Field(body, "enabled");
                        if (!(enabled is bool)) return;
                        history.SetEnabled((bool)enabled);
                        EmitHistory();
                        break;
                    case "clear":
                        history.Clear();
                        EmitHistory("Listening history cleared.");
                        break;
                    case "record":
                        if (history.Record(ListeningHistory.Field(body, "epoch") as string,
                            ListeningHistory.Field(body, "entry") as Dictionary<string, object>)) EmitHistory();
                        break;
                    case "export":
                        if (historyExportOpen) return;
                        historyExportOpen = true;
                        // Modal dialogs must open after WebView2's message callback returns.
                        BeginInvoke(new Action(ExportHistory));
                        break;
                }
            }
            catch (IOException) { EmitHistory("Listening history could not be saved.", true); }
            catch (UnauthorizedAccessException) { EmitHistory("Listening history could not be saved.", true); }
            catch (InvalidDataException) { EmitHistory("Listening history could not be saved.", true); }
        }
        private void ExportHistory()
        {
            try
            {
                if (closing) return;
                using (var dialog = new SaveFileDialog
                {
                    Title = "Export listening history", Filter = "JSON files (*.json)|*.json", DefaultExt = "json",
                    FileName = "iTool-listening-history.json", AddExtension = true, OverwritePrompt = true
                })
                {
                    if (dialog.ShowDialog(this) != DialogResult.OK) { EmitHistory(); return; }
                    history.Export(dialog.FileName);
                    EmitHistory("Listening history exported.");
                }
            }
            catch (IOException) { EmitHistory("Listening history could not be exported.", true); }
            catch (UnauthorizedAccessException) { EmitHistory("Listening history could not be exported.", true); }
            catch (InvalidDataException) { EmitHistory("Listening history could not be exported.", true); }
            finally { historyExportOpen = false; }
        }
        private void Notice(string text)
        {
            if (!String.IsNullOrEmpty(text)) Script("document.dispatchEvent(new CustomEvent('windowsHostNotice',{detail:" + CatalogUpdater.Serializer().Serialize(text) + "}))");
        }
        private void UpdateState(string kind, string text, string button, bool busy, bool staged)
        {
            Script("window.macUpdateState?.apply(null," + CatalogUpdater.Serializer().Serialize(new object[] {kind, text, button, busy, staged}) + ")");
        }
        private static bool InternetAvailable()
        {
            // Network List Manager distinguishes Internet access from a connected LAN.
            // Reading its status sends no probe to the catalog or another web endpoint.
            object manager = null;
            try
            {
                Type type = Type.GetTypeFromCLSID(new Guid("DCB00C01-570F-4A9B-8D69-199FDBA5723B"));
                manager = Activator.CreateInstance(type);
                return (bool)type.InvokeMember("IsConnectedToInternet", BindingFlags.GetProperty, null, manager, null);
            }
            catch (COMException) { }
            catch (TargetInvocationException) { }
            catch (MissingMemberException) { }
            catch (UnauthorizedAccessException) { }
            finally { if (manager != null) Marshal.ReleaseComObject(manager); }
            // Use interface status if the system connectivity service is unavailable.
            try { return NetworkInterface.GetIsNetworkAvailable(); }
            catch (NetworkInformationException) { return true; }
        }

        private Task CheckLaunchUpdates()
        {
            bool online = InternetAvailable();
            return Task.WhenAll(UpdateCatalog(true, online), UpdateApplication(true, online));
        }

        private void StopConnectivityCheckIfFinished()
        {
            if (!startupCatalog.Pending && !startupApp.Pending) updateConnectivity.Stop();
        }

        private bool ShouldUpdate(string kind, StartupUpdateCheck startup, bool automatic, bool? knownOnline, CancellationTokenSource active)
        {
            if (closing) return false;
            bool online = !startup.Pending || active != null || (knownOnline ?? InternetAvailable());
            UpdateCheckAction action = startup.Request(automatic, online, active != null);
            StopConnectivityCheckIfFinished();
            if (action == UpdateCheckAction.Cancel) active.Cancel();
            if (action == UpdateCheckAction.WaitForInternet)
            {
                if (!updateConnectivity.Enabled) updateConnectivity.Start();
                string message = kind == "app" ? "Waiting for internet to check for app updates." : "Waiting for internet to check the catalog.";
                UpdateState(kind, message, "Check now", false, false);
            }
            return action == UpdateCheckAction.Check;
        }

        private async Task UpdateCatalog(bool automatic, bool? online = null)
        {
            if (!ShouldUpdate("catalog", startupCatalog, automatic, online, catalogCheck)) return;
            using (var cts = catalogCheck = new CancellationTokenSource())
            {
                try
                {
                    UpdateState("catalog", "Checking the public catalog…", "Cancel", true, false);
                    var result = await CatalogUpdater.CheckAsync(catalog, cts.Token);
                    cts.Token.ThrowIfCancellationRequested();
                    if (closing) return;
                    CatalogCache.Save(result.Catalog, result.CheckedAtUtc);
                    startupCatalog.Succeeded(); StopConnectivityCheckIfFinished();
                    catalog = result.Catalog; catalogJson = CatalogUpdater.Serializer().Serialize(catalog);
                    Emit("applyMacCatalog", catalog);
                    UpdateState("catalog", result.Changes.Summary, "Check now", false, false);
                }
                catch (OperationCanceledException) { UpdateState("catalog", "Check canceled.", "Check now", false, false); }
                catch (Exception) { UpdateState("catalog", "Could not update. Your offline catalog is available.", "Try again", false, false); }
                finally { catalogCheck = null; }
            }
        }
        private async Task UpdateApplication(bool automatic, bool? online = null)
        {
            if (appUpdateFlow.Installing || !ShouldUpdate("app", startupApp, automatic, online, appCheck)) return;
            using (var cts = appCheck = new CancellationTokenSource())
            {
                try
                {
                    bool restart = await appUpdateFlow.Run(automatic,
                        async release => {
                            // A modal dialog must open after WebView2 has returned from its message callback.
                            await Task.Yield();
                            cts.Token.ThrowIfCancellationRequested();
                            return !closing && WindowsAppUpdatePrompt.Confirm(this, release.TagName);
                        }, (text, button, busy, staged) => UpdateState("app", text, button, busy, staged), cts.Token);
                    startupApp.Succeeded();
                    if (restart) Close();
                }
                catch (OperationCanceledException)
                {
                    UpdateState("app", cts.IsCancellationRequested ? "App update canceled." : "The app update timed out.",
                        appUpdateFlow.HasOffer ? "Review update" : "Check now", false, false);
                }
                catch (Exception)
                {
                    UpdateState("app", "The app update could not be checked or verified.",
                        appUpdateFlow.HasOffer ? "Review update" : "Try again", false, false);
                }
                finally
                {
                    if (appUpdateFlow.HasOffer) startupApp.Succeeded();
                    if (!closing) StopConnectivityCheckIfFinished();
                    appCheck = null;
                }
            }
        }

        private void SetFullscreen(bool enabled)
        {
            if (fullScreen == enabled) return;
            fullScreen = enabled;
            if (enabled)
            {
                previousState = WindowState;
                previousBounds = WindowState == FormWindowState.Normal ? Bounds : RestoreBounds;
                Screen screen = Screen.FromControl(this);
                WindowState = FormWindowState.Normal; FormBorderStyle = FormBorderStyle.None; Bounds = screen.Bounds;
            }
            else { FormBorderStyle = FormBorderStyle.Sizable; Bounds = previousBounds; WindowState = previousState; }
        }
        private static string BoundsFile { get { return Path.Combine(DesktopBootstrap.Profile, "window.json"); } }
        private void RestoreBoundsFromProfile()
        {
            try
            {
                if (!File.Exists(BoundsFile)) return;
                var data = CatalogUpdater.Serializer().Deserialize<int[]>(File.ReadAllText(BoundsFile));
                if (data == null || data.Length != 5) return;
                Rectangle rect = new Rectangle(data[0], data[1], data[2], data[3]);
                if (rect.Width < MinimumSize.Width || rect.Height < MinimumSize.Height || !Screen.AllScreens.Any(s => s.WorkingArea.IntersectsWith(new Rectangle(rect.Location, new Size(100, 40))))) return;
                StartPosition = FormStartPosition.Manual; Bounds = rect;
                if (data[4] == 1) WindowState = FormWindowState.Maximized;
            }
            catch (Exception) { }
        }
        private void SaveBounds()
        {
            try
            {
                Rectangle rect = fullScreen ? previousBounds : WindowState == FormWindowState.Normal ? Bounds : RestoreBounds;
                bool max = (fullScreen ? previousState : WindowState) == FormWindowState.Maximized;
                Directory.CreateDirectory(DesktopBootstrap.Profile);
                File.WriteAllText(BoundsFile, CatalogUpdater.Serializer().Serialize(new int[] { rect.X, rect.Y, rect.Width, rect.Height, max ? 1 : 0 }));
            }
            catch (Exception) { }
        }
    }
}
