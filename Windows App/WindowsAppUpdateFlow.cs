using System;
using System.Threading;
using System.Threading.Tasks;

namespace ToolDriveOffline
{
    internal sealed class WindowsAppUpdateFlow
    {
        readonly Func<CancellationToken, Task<AppRelease>> check;
        readonly Func<AppRelease, CancellationToken, Task<string>> download;
        readonly Func<AppRelease, string, string> install;
        AppRelease offer;
        string verifiedPath;

        internal WindowsAppUpdateFlow(Func<CancellationToken, Task<AppRelease>> check,
            Func<AppRelease, CancellationToken, Task<string>> download, Func<AppRelease, string, string> install)
        {
            this.check = check;
            this.download = download;
            this.install = install;
        }

        internal bool HasOffer { get { return offer != null; } }
        internal bool Installing { get; private set; }

        // True means the verified replacement helper started and is waiting for this process to exit.
        internal async Task<bool> Run(bool automatic, Func<AppRelease, Task<bool>> confirm,
            Action<string, string, bool, bool> status, CancellationToken token)
        {
            if (automatic && HasOffer) return false;
            if (!HasOffer)
            {
                status("Checking for a newer version…", "Cancel", true, false);
                offer = await check(token);
                token.ThrowIfCancellationRequested();
                if (offer == null)
                {
                    status("You have the latest version.", "Check now", false, false);
                    return false;
                }
            }

            string available = "iTool " + offer.TagName + " is available.";
            status(available, "Review update", false, verifiedPath != null);
            if (!await confirm(offer)) return false;
            token.ThrowIfCancellationRequested();

            if (verifiedPath == null)
            {
                status("Downloading and verifying " + offer.TagName + "…", "Cancel", true, false);
                verifiedPath = await download(offer, token);
            }
            token.ThrowIfCancellationRequested();
            status("Restarting to install " + offer.TagName + "…", "Restarting…", true, false);
            string error;
            Installing = true;
            try { error = await Task.Run(() => install(offer, verifiedPath)); }
            finally { Installing = false; }
            if (error == null) return true;
            // Verify the candidate again on retry; a damaged or missing file can be redownloaded.
            verifiedPath = null;
            status(error, "Review update", false, false);
            return false;
        }
    }
}
