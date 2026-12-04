using System;
using System.Drawing;
using System.IO;
using System.Threading;
using System.Threading.Tasks;
using System.Windows.Forms;
using Microsoft.Web.WebView2.Core;
using Microsoft.Web.WebView2.WinForms;

namespace ToolDriveOffline
{
    internal sealed class ToolDriveAccountWindow : Form
    {
        private readonly WebView2 browser = new WebView2();
        private readonly TableLayoutPanel editor = new TableLayoutPanel();
        private readonly Label context = new Label(), status = new Label();
        private readonly ComboBox rating = new ComboBox();
        private readonly TextBox review = new TextBox();
        private readonly Button save = new Button(), signIn = new Button(), retry = new Button(), resume = new Button();
        private readonly FlowLayoutPanel accountBar = new FlowLayoutPanel();
        private readonly System.Windows.Forms.Timer loginTimer = new System.Windows.Forms.Timer { Interval = 1000 };
        private ToolDriveAccountRoute target;
        private ToolDriveReviewService service;
        private CancellationTokenSource reading;
        private bool accountPage, posting, uncertain, checkingLogin, openingLogin, accountLoaded;
        private ulong lastNavigation;
        private string signedInAccount, draftAccount, originalReview = "";
        private int originalRating;

        internal ToolDriveAccountWindow(ToolDriveAccountRoute initial)
        {
            ClientSize = new Size(720, 520);
            MinimumSize = new Size(480, 360);
            StartPosition = FormStartPosition.CenterParent;
            browser.Dock = DockStyle.Fill;
            browser.CreationProperties = new CoreWebView2CreationProperties {
                UserDataFolder = Path.Combine(DesktopBootstrap.Profile, "ToolDriveAccount")
            };

            var layout = new TableLayoutPanel { Dock = DockStyle.Fill, RowCount = 3, ColumnCount = 1 };
            layout.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100));
            layout.RowStyles.Add(new RowStyle(SizeType.AutoSize));
            layout.RowStyles.Add(new RowStyle(SizeType.Percent, 100));
            layout.RowStyles.Add(new RowStyle(SizeType.AutoSize));
            accountBar.AutoSize = true;
            accountBar.Dock = DockStyle.Fill;
            SetButton(resume, "Return to review", delegate { SetDestination(target); });
            var reload = new Button();
            SetButton(reload, "Reload account", delegate { OpenAccount(loginTimer.Enabled); });
            accountBar.Controls.AddRange(new Control[] { resume, reload });
            var body = new Panel { Dock = DockStyle.Fill };
            BuildEditor();
            body.Controls.Add(editor);
            body.Controls.Add(browser);
            status.AutoSize = true;
            status.Dock = DockStyle.Fill;
            status.UseMnemonic = false;
            status.Padding = new Padding(12, 7, 12, 10);
            layout.Controls.Add(accountBar, 0, 0);
            layout.Controls.Add(body, 0, 1);
            layout.Controls.Add(status, 0, 2);
            Controls.Add(layout);

            loginTimer.Tick += async delegate { await CheckLogin(); };
            SetDestination(initial);
            Shown += async delegate { await InitializeBrowser(); };
            FormClosing += delegate(object sender, FormClosingEventArgs e) {
                if (e.CloseReason == CloseReason.UserClosing && (posting || !CanDiscardDraft())) { e.Cancel = true; return; }
                if (reading != null) reading.Cancel();
            };
            FormClosed += delegate { loginTimer.Dispose(); };
        }

        private void BuildEditor()
        {
            editor.Dock = DockStyle.Fill;
            editor.Padding = new Padding(12);
            editor.ColumnCount = 1;
            editor.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100));
            editor.RowCount = 5;
            for (int n = 0; n < 5; n++)
                editor.RowStyles.Add(new RowStyle(n == 3 ? SizeType.Percent : SizeType.AutoSize, n == 3 ? 100 : 0));
            context.AutoSize = true;
            context.UseMnemonic = false;
            context.Dock = DockStyle.Fill;
            context.Margin = new Padding(3, 3, 3, 10);
            var scoreRow = new FlowLayoutPanel { Dock = DockStyle.Fill, AutoSize = true };
            var scoreLabel = new Label { Text = "Rating (1–10)", AutoSize = true, Anchor = AnchorStyles.Left };
            rating.AccessibleName = "Recording rating, 1 to 10";
            rating.DropDownStyle = ComboBoxStyle.DropDownList;
            rating.Items.Add("Select rating");
            for (int value = 1; value <= 10; value++) rating.Items.Add(value);
            rating.SelectedIndex = 0;
            rating.SelectedIndexChanged += delegate { UpdateControls(); };
            scoreRow.Controls.AddRange(new Control[] { scoreLabel, rating });
            var textLabel = new Label { Text = "Your review", AutoSize = true, Margin = new Padding(3, 9, 3, 4) };
            review.AccessibleName = textLabel.Text;
            review.Multiline = true;
            review.AcceptsReturn = true;
            review.MaxLength = 0;
            review.ScrollBars = ScrollBars.Vertical;
            review.Dock = DockStyle.Fill;
            review.TextChanged += delegate { UpdateControls(); };
            var actions = new FlowLayoutPanel { Dock = DockStyle.Fill, AutoSize = true, Padding = new Padding(0, 6, 0, 0) };
            SetButton(save, "Submit review", async delegate { await Submit(); });
            SetButton(signIn, "Sign in to Tool Drive", delegate { OpenAccount(signedInAccount == null); });
            SetButton(retry, "Check again", delegate { SetDestination(target); });
            actions.Controls.AddRange(new Control[] { save, signIn, retry });
            editor.Controls.Add(context, 0, 0);
            editor.Controls.Add(scoreRow, 0, 1);
            editor.Controls.Add(textLabel, 0, 2);
            editor.Controls.Add(review, 0, 3);
            editor.Controls.Add(actions, 0, 4);
        }

        private static void SetButton(Button button, string text, EventHandler click)
        {
            button.AutoSize = true;
            button.Text = text;
            button.Click += click;
        }

        private string ReviewText { get { return (review.Text ?? "").Replace("\r\n", "\n").Replace('\r', '\n'); } }
        private bool Dirty { get { return rating.SelectedIndex != originalRating || ReviewText != originalReview; } }

        private bool CanDiscardDraft()
        {
            return !Dirty || MessageBox.Show(this, "Discard your unsaved review for " + target.Description + "?",
                "Discard review", MessageBoxButtons.YesNo, MessageBoxIcon.Question,
                MessageBoxDefaultButton.Button2) == DialogResult.Yes;
        }

        private void UpdateControls()
        {
            bool active = !posting && reading == null && signedInAccount != null;
            rating.Enabled = active;
            review.ReadOnly = !active;
            save.Enabled = active && Dirty && rating.SelectedIndex > 0 && !String.IsNullOrWhiteSpace(ReviewText);
            save.Text = originalRating > 0 ? "Save changes" : "Submit review";
            signIn.Enabled = !posting && service != null;
            signIn.Text = signedInAccount != null ? "Tool Drive account" : "Sign in to Tool Drive";
            retry.Enabled = !posting && reading == null && service != null;
        }

        private async Task InitializeBrowser()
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
                    if (!ToolDriveAccountRoute.Allowed(e.Uri)) e.Cancel = true;
                    else { lastNavigation = e.NavigationId; accountLoaded = false; }
                };
                core.NewWindowRequested += (s, e) => {
                    e.Handled = true;
                    if (accountPage && ToolDriveAccountRoute.Allowed(e.Uri)) core.Navigate(e.Uri);
                };
                core.NavigationCompleted += (s, e) => {
                    if (e.NavigationId != lastNavigation) return;
                    accountLoaded = e.IsSuccess;
                    if (accountPage && !e.IsSuccess && e.WebErrorStatus != CoreWebView2WebErrorStatus.OperationCanceled)
                        status.Text = "The account page could not load. Check your connection and select Reload account.";
                };
                service = new ToolDriveReviewService();
                SetDestination(accountPage ? ToolDriveAccountRoute.Account : target);
            }
            catch (Exception)
            {
                if (!IsDisposed && !Disposing) status.Text = "The Tool Drive session could not start. Close this window and try again.";
            }
        }

        internal async void SetDestination(ToolDriveAccountRoute next)
        {
            if (posting || next == null) return;
            if (next == ToolDriveAccountRoute.Account) { OpenAccount(); return; }
            if (target == null || next.SourceId != target.SourceId || next.ShowId != target.ShowId)
            {
                if (!CanDiscardDraft()) return;
                draftAccount = null;
                uncertain = false;
                SetOriginal(0, "", true);
            }
            target = next;
            loginTimer.Stop();
            accountPage = false;
            signedInAccount = null;
            Text = "Review recording · iTool";
            context.Text = next.Description;
            accountBar.Visible = browser.Visible = false;
            editor.Visible = true;
            status.Text = "Checking your Tool Drive review…";
            if (reading != null) reading.Cancel();
            UpdateControls();
            if (service == null) return;
            using (var current = new CancellationTokenSource())
            {
                reading = current;
                UpdateControls();
                try
                {
                    var address = await target.AddressAsync(current.Token);
                    current.Token.ThrowIfCancellationRequested();
                    if (address == null) { status.Text = "This recording is no longer available to review."; return; }
                    await Navigate(address, current.Token);
                    current.Token.ThrowIfCancellationRequested();
                    var reply = await service.Run(browser.CoreWebView2, next);
                    current.Token.ThrowIfCancellationRequested();
                    ApplyRead(reply);
                }
                catch (OperationCanceledException) { }
                catch (Exception)
                {
                    if (!current.IsCancellationRequested) status.Text = "Couldn’t load your review. Check your connection and select Check again.";
                }
                finally { if (reading == current) { reading = null; if (!IsDisposed) UpdateControls(); } }
            }
        }

        private void OpenAccount(bool forLogin = false)
        {
            if (posting) return;
            if (reading != null) reading.Cancel();
            accountPage = true;
            accountLoaded = false;
            signedInAccount = null;
            Text = "Tool Drive account · iTool";
            editor.Visible = false;
            accountBar.Visible = browser.Visible = true;
            resume.Visible = target != null;
            status.Text = target == null ? "tooldriveproject.net" : "Return to your review when you’re ready.";
            loginTimer.Enabled = openingLogin = forLogin;
            if (service != null) browser.CoreWebView2.Navigate(ToolDriveAccountRoute.Home.AbsoluteUri);
        }

        private async Task CheckLogin()
        {
            if (checkingLogin || !accountPage || !accountLoaded || service == null || !ToolDriveAccountRoute.Allowed(browser.CoreWebView2.Source)) return;
            checkingLogin = true;
            try
            {
                // Only inspect the site's public account menu. The site owns all credential fields.
                string script = "(() => { if(location.origin !== 'https://tooldriveproject.net') return ''; " +
                    "if(document.querySelector('#auth-modal-overlay.open, #displayname-modal-overlay.open, #displayname-confirm-overlay.open')) return 'open'; " +
                    "if(document.querySelector('#nav-auth-slot #user-menu, #mobile-nav-auth-slot #mnav-account')) return 'ready'; " +
                    (openingLogin ? "const login = document.querySelector('#nav-auth-slot a[onclick*=login]'); if(login){ login.click(); return 'open'; } " : "") +
                    "return ''; })()";
                string state = await browser.CoreWebView2.ExecuteScriptAsync(script);
                if (IsDisposed || Disposing || !accountPage || !loginTimer.Enabled) return;
                if (state == "\"open\"") openingLogin = false;
                if (state == "\"ready\"") SetDestination(target);
            }
            catch (Exception) { /* Return to review remains available if the page changes. */ }
            finally { checkingLogin = false; }
        }

        private async Task Navigate(Uri address, CancellationToken token)
        {
            var core = browser.CoreWebView2;
            var done = new TaskCompletionSource<bool>(TaskCreationOptions.RunContinuationsAsynchronously);
            ulong? navigationId = null;
            EventHandler<CoreWebView2NavigationStartingEventArgs> started = (s, e) => {
                if (navigationId == null && e.Uri == address.AbsoluteUri) navigationId = e.NavigationId;
            };
            EventHandler<CoreWebView2NavigationCompletedEventArgs> completed = (s, e) => {
                if (e.NavigationId == navigationId) done.TrySetResult(e.IsSuccess);
            };
            core.NavigationStarting += started;
            core.NavigationCompleted += completed;
            try
            {
                using (token.Register(() => done.TrySetCanceled()))
                using (var timeout = new System.Threading.Timer(_ => done.TrySetResult(false), null, 30000, Timeout.Infinite))
                {
                    core.Navigate(address.AbsoluteUri);
                    if (!await done.Task) throw new IOException();
                }
            }
            finally { if (!IsDisposed && !Disposing) { core.NavigationStarting -= started; core.NavigationCompleted -= completed; } }
        }

        private void SetOriginal(int score, string text, bool show)
        {
            originalRating = score;
            originalReview = (text ?? "").Replace("\r\n", "\n").Replace('\r', '\n');
            if (!show) return;
            rating.SelectedIndex = score;
            review.Text = originalReview.Replace("\n", Environment.NewLine);
        }

        private void ApplyRead(ToolDriveReviewService.Result reply)
        {
            if (reply.state != "ready" || String.IsNullOrEmpty(reply.account) || reply.rating < 1 || reply.rating > 10)
            {
                status.Text = reply.message ?? (reply.state == "signedOut"
                    ? "Sign in to Tool Drive to review this recording." : "Couldn’t load your review. Select Check again to retry.");
                return;
            }
            bool keepDraft = Dirty;
            if (keepDraft && draftAccount != null && draftAccount != reply.account)
            {
                if (!CanDiscardDraft()) { status.Text = "Sign in with the account you started this review with to continue."; return; }
                keepDraft = false;
            }
            draftAccount = signedInAccount = reply.account;
            int score = reply.rating ?? 0;
            string serverText = (reply.review ?? "").Replace("\r\n", "\n").Replace('\r', '\n');
            bool checkingPost = uncertain, alreadySaved = uncertain && keepDraft &&
                rating.SelectedIndex == score && ReviewText.Trim() == serverText;
            // Preserve just the edited fields if the server changed the other field since the last read.
            int nextRating = keepDraft && !alreadySaved && rating.SelectedIndex != originalRating ? rating.SelectedIndex : score;
            string nextText = keepDraft && !alreadySaved && ReviewText != originalReview ? ReviewText : serverText;
            uncertain = false;
            SetOriginal(score, serverText, false);
            rating.SelectedIndex = nextRating;
            review.Text = nextText.Replace("\n", Environment.NewLine);
            status.Text = checkingPost ? (Dirty ? "Your draft differs from the published review. Check it before submitting again."
                : "Your review was saved on Tool Drive.") : originalRating > 0
                ? "Your published review is available to edit." : "Your review will be published on Tool Drive.";
        }

        private async Task Submit()
        {
            if (!save.Enabled || signedInAccount == null || reading != null || posting) return;
            posting = true;
            UpdateControls();
            status.Text = "Submitting your review…";
            try
            {
                var reply = await service.Run(browser.CoreWebView2, target, signedInAccount, rating.SelectedIndex, ReviewText);
                if (IsDisposed || Disposing) return;
                if (reply.state == "saved")
                {
                    SetOriginal(reply.rating ?? rating.SelectedIndex, reply.review ?? ReviewText, true);
                    status.Text = "Your rating and review were saved on Tool Drive.";
                }
                else
                {
                    signedInAccount = null;
                    uncertain = reply.state == "unknown";
                    status.Text = reply.message ?? (reply.state == "signedOut" ? "Sign in again to submit your draft."
                        : "Check your published review before trying again. Your draft is still here.");
                }
            }
            catch (Exception)
            {
                signedInAccount = null;
                uncertain = true;
                if (!IsDisposed) status.Text = "Couldn’t confirm submission. Select Check again to compare your draft with Tool Drive.";
            }
            finally { posting = false; if (!IsDisposed && !Disposing) UpdateControls(); }
        }
    }
}
