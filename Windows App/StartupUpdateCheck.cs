namespace ToolDriveOffline
{
    internal enum UpdateCheckAction { Ignore, WaitForInternet, Check, Cancel }

    // All requests arrive on the window thread. Keep the deferred launch check separate
    // from the Check now / Cancel button so reconnecting can never cancel a manual check.
    internal sealed class StartupUpdateCheck
    {
        internal bool Pending { get; private set; }
        bool waiting;

        internal StartupUpdateCheck() { Pending = true; }

        internal UpdateCheckAction Request(bool automatic, bool online, bool checking)
        {
            if (checking)
            {
                if (automatic) return UpdateCheckAction.Ignore;
                Pending = false;
                return UpdateCheckAction.Cancel;
            }
            if (automatic && !Pending) return UpdateCheckAction.Ignore;
            if (automatic && !online)
            {
                if (waiting) return UpdateCheckAction.Ignore;
                waiting = true;
                return UpdateCheckAction.WaitForInternet;
            }
            waiting = false;
            // A manual attempt while offline may still succeed (e.g. OS status is stale).
            // If it fails, the deferred launch check gets its chance when internet returns.
            if (online) Pending = false;
            return UpdateCheckAction.Check;
        }

        internal void Succeeded() { Pending = false; }
    }
}
