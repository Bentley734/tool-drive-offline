using System;
using System.Drawing;
using System.IO;
using System.Threading;
using System.Windows.Forms;
using Microsoft.Web.WebView2.Core;
using Microsoft.Web.WebView2.WinForms;

namespace ToolDriveOffline
{
    // The official site handles the user's credentials, votes and sign-out in its own browser profile.
    internal sealed class ToolDriveAccountWindow : Form
    {
        private readonly WebView2 browser = new WebView2();
        private readonly Button recording = new Button();
        private readonly Label status = new Label();
        private ToolDriveAccountRoute destination;
        private ToolDriveAccountRoute selectedRecording;
        private CancellationTokenSource lookup;
        private bool initialized;

        internal ToolDriveAccountWindow(ToolDriveAccountRoute initial)
        {
            Text = "Tool Drive Project · iTool";
            ClientSize = new Size(950, 740);
            MinimumSize = new Size(600, 440);
            StartPosition = FormStartPosition.CenterParent;
            browser.Dock = DockStyle.Fill;
            browser.CreationProperties = new CoreWebView2CreationProperties {
                UserDataFolder = Path.Combine(DesktopBootstrap.Profile, "ToolDriveAccount")
            };
            var bar = new FlowLayoutPanel { Dock = DockStyle.Top, AutoSize = true, Padding = new Padding(4) };
            var account = new Button { Text = "Tool Drive Project", AutoSize = true };
            account.Click += delegate { SetDestination(ToolDriveAccountRoute.Account); };
            recording.Text = "Return to recording";
            recording.AutoSize = true;
            recording.Click += delegate { if (selectedRecording != null) SetDestination(selectedRecording); };
            var reload = new Button { Text = "Reload", AutoSize = true };
            reload.Click += delegate {
                if (!initialized) return;
                if (!browser.Visible) SetDestination(destination);
                else browser.Reload();
            };
            bar.Controls.AddRange(new Control[] { account, recording, reload });
            status.AutoEllipsis = true;
            status.Padding = new Padding(7, 4, 7, 0);
            status.Dock = DockStyle.Bottom;
            status.Height = 27;
            Controls.Add(browser);
            Controls.Add(bar);
            Controls.Add(status);
            SetDestination(initial);
            FormClosing += delegate { if (lookup != null) lookup.Cancel(); };
            Shown += async delegate
            {
                try
                {
                    await browser.EnsureCoreWebView2Async(null);
                    if (IsDisposed || Disposing) return;
                    var core = browser.CoreWebView2;
                    core.Settings.IsWebMessageEnabled = false;
                    core.Settings.AreHostObjectsAllowed = false;
                    core.Settings.AreDevToolsEnabled = false;
                    core.Settings.AreDefaultContextMenusEnabled = false;
                    core.Settings.IsBuiltInErrorPageEnabled = false;
                    core.PermissionRequested += (s, e) => { e.State = CoreWebView2PermissionState.Deny; };
                    core.DownloadStarting += (s, e) => { e.Cancel = true; };
                    core.NavigationStarting += (s, e) => {
                        if (ToolDriveAccountRoute.Allowed(e.Uri)) { if (browser.Visible) status.Text = "tooldriveproject.net"; }
                        else { e.Cancel = true; status.Text = "Only Tool Drive Project pages can open here."; }
                    };
                    core.NewWindowRequested += (s, e) => {
                        e.Handled = true;
                        if (browser.Visible && ToolDriveAccountRoute.Allowed(e.Uri)) core.Navigate(e.Uri);
                    };
                    core.NavigationCompleted += (s, e) => {
                        if (browser.Visible && !e.IsSuccess && e.WebErrorStatus != CoreWebView2WebErrorStatus.OperationCanceled)
                            status.Text = "Tool Drive Project could not load. Check your connection and select Reload.";
                    };
                    initialized = true;
                    SetDestination(destination);
                }
                catch (Exception) {
                    if (!IsDisposed && !Disposing) status.Text = "The account browser could not start. Close this window and try again.";
                }
            };
        }

        internal async void SetDestination(ToolDriveAccountRoute target)
        {
            if (lookup != null) lookup.Cancel();
            destination = target;
            if (target != ToolDriveAccountRoute.Account) selectedRecording = target;
            recording.Enabled = selectedRecording != null;
            if (!initialized) return;

            using (var current = new CancellationTokenSource())
            {
                lookup = current;
                try
                {
                    browser.Visible = false;
                    status.Text = "Checking the selected recording on Tool Drive Project…";
                    Uri address = await target.AddressAsync(current.Token);
                    if (current.IsCancellationRequested || IsDisposed || Disposing) return;
                    if (address == null)
                    {
                        status.Text = "This recording is no longer listed as available. Select Reload to check again.";
                        return;
                    }
                    browser.Visible = true;
                    browser.CoreWebView2.Navigate(address.AbsoluteUri);
                }
                catch (Exception)
                {
                    if (!current.IsCancellationRequested && !IsDisposed && !Disposing)
                        status.Text = "Could not verify the recording online. Check your connection and select Reload.";
                }
                finally { if (lookup == current) lookup = null; }
            }
        }
    }
}
