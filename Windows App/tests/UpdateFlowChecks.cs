using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Threading;
using System.Threading.Tasks;

namespace ToolDriveOffline
{
    static class UpdateFlowChecks
    {
        static void Check(bool valid, string text)
        {
            if (!valid) throw new Exception(text);
            Console.WriteLine("PASS " + text);
        }

        static void CheckStartup()
        {
            var state = new StartupUpdateCheck();
            Check(state.Request(true, true, false) == UpdateCheckAction.Check && state.Request(true, true, false) == UpdateCheckAction.Ignore,
                "Connected launch triggers one check");
            state = new StartupUpdateCheck();
            Check(state.Request(true, false, false) == UpdateCheckAction.WaitForInternet && state.Request(true, false, false) == UpdateCheckAction.Ignore,
                "Offline launch defers until an internet connection is available");
            Check(state.Request(false, false, false) == UpdateCheckAction.Check && state.Request(true, true, true) == UpdateCheckAction.Ignore &&
                state.Request(true, true, false) == UpdateCheckAction.Check, "Reconnect cannot cancel an ongoing manual check");
            Check(state.Request(false, true, true) == UpdateCheckAction.Cancel && state.Request(true, true, false) == UpdateCheckAction.Ignore,
                "Explicit cancel ends the pending launch check");
            state = new StartupUpdateCheck();
            Check(state.Request(false, true, false) == UpdateCheckAction.Check && state.Request(true, true, false) == UpdateCheckAction.Ignore &&
                state.Request(false, true, false) == UpdateCheckAction.Check, "Manual refresh can satisfy startup and remains available later");
            state = new StartupUpdateCheck();
            state.Request(false, false, false);
            state.Succeeded();
            Check(state.Request(true, true, false) == UpdateCheckAction.Ignore, "Successful manual check consumes a deferred launch check");
        }

        static async Task CheckOffers()
        {
            var log = new List<string>();
            var release = new AppRelease { TagName = "v9.1.2" };
            bool accept = false;
            var flow = new WindowsAppUpdateFlow(token => { log.Add("check"); return Task.FromResult(release); },
                (offer, token) => { log.Add("download"); return Task.FromResult("verified.exe"); },
                (offer, path) => { log.Add("install " + path); return null; });
            Func<AppRelease, Task<bool>> confirm = offer => { log.Add("offer " + offer.TagName); return Task.FromResult(accept); };
            Action<string, string, bool, bool> status = delegate { };
            Check(!await flow.Run(true, confirm, status, CancellationToken.None) && log.SequenceEqual(new[] { "check", "offer v9.1.2" }),
                "Later returns without downloading or installing");
            Check(!await flow.Run(true, confirm, status, CancellationToken.None) && log.Count == 2, "A deferred offer never reprompts automatically");
            accept = true;
            Check(await flow.Run(false, confirm, status, CancellationToken.None) &&
                log.SequenceEqual(new[] { "check", "offer v9.1.2", "offer v9.1.2", "download", "install verified.exe" }),
                "Explicit acceptance downloads once and starts the replacement helper");
            log.Clear();
            var latest = new WindowsAppUpdateFlow(token => Task.FromResult<AppRelease>(null),
                (offer, token) => { throw new Exception("Unexpected download"); }, (offer, path) => { throw new Exception("Unexpected install"); });
            Check(!await latest.Run(true, confirm, status, CancellationToken.None) && log.Count == 0, "Current version opens without a prompt");
            var broken = new WindowsAppUpdateFlow(token => Task.FromResult(release), (offer, token) => {
                throw new InvalidDataException("Digest mismatch");
            }, (offer, path) => { throw new Exception("Unexpected install"); });
            bool failed = false;
            try { await broken.Run(true, confirm, status, CancellationToken.None); } catch (InvalidDataException) { failed = true; }
            Check(failed, "Download verification failure cannot start the helper");
            using (var cancel = new CancellationTokenSource())
            {
                var cancelled = new WindowsAppUpdateFlow(token => Task.FromResult(release), (offer, token) => {
                    cancel.Cancel();
                    return Task.FromResult("file.exe");
                }, (offer, path) => { throw new Exception("Unexpected install"); });
                bool stopped = false;
                try { await cancelled.Run(true, confirm, status, cancel.Token); } catch (OperationCanceledException) { stopped = true; }
                Check(stopped, "Cancellation before install keeps the current app running");
            }
        }

        static int Main()
        {
            try { CheckStartup(); CheckOffers().GetAwaiter().GetResult(); return 0; }
            catch (Exception e) { Console.Error.WriteLine(e); return 1; }
        }
    }
}
