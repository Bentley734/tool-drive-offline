using System;
using System.Collections;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Net.Http;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using System.Threading.Tasks;

namespace ToolDriveOffline
{
    internal sealed partial class WindowsMediaService
    {
        const long MaxLiveAlbumID = 9007199254740991L;
        const int MaxLiveAlbumTracks = 25, MaxLiveAlbumAliases = 8, MaxLiveAlbumSources = 6;
        const int MaxLiveAlbumManifests = 48;
        readonly object liveAlbumGate = new object();
        LiveAlbumWork activeLiveAlbum;
        LiveAlbumPlexInventory liveAlbumInventory;

        sealed class LiveAlbumTrack
        {
            public string Title;
            public HashSet<string> Titles;
            public List<SourceRef> Candidates;
        }

        sealed class LiveAlbumWork
        {
            public long RequestId;
            public bool Plex;
            public int Completed, Total;
            public CancellationTokenSource Stop;
            public readonly List<object> Entries = new List<object>();
        }

        sealed class LiveAlbumPlexInventory
        {
            public long RequestId;
            public Server Server;
            public string LibraryId;
            public Dictionary<Tuple<string, int>, List<MediaTrack>> Recordings;
        }

        static string LiveAlbumTitleKey(string title)
        {
            if (String.IsNullOrWhiteSpace(title)) return "";
            string decomposed;
            try { decomposed = title.Normalize(NormalizationForm.FormD).ToLowerInvariant(); }
            catch (ArgumentException) { return ""; }
            var folded = new StringBuilder(decomposed.Length);
            foreach (char ch in decomposed)
            {
                var kind = CharUnicodeInfo.GetUnicodeCategory(ch);
                if (kind == UnicodeCategory.NonSpacingMark || kind == UnicodeCategory.SpacingCombiningMark ||
                    kind == UnicodeCategory.EnclosingMark) continue;
                if (ch == 'æ') folded.Append("ae");
                else folded.Append(ch);
            }
            return Regex.Replace(folded.ToString(), @"\s+", " ").Trim();
        }

        static string LiveAlbumLabel(object value)
        {
            var label = value as string;
            if (String.IsNullOrWhiteSpace(label) || label.Length > 300 || label.Any(Char.IsControl))
                throw Problem("The live album has an invalid title.");
            return label.Trim();
        }

        static long LiveAlbumInteger(Dictionary<string, object> row, string key)
        {
            object value = Get(row, key);
            if (value is int) return (int)value;
            if (value is long) return (long)value;
            return -1;
        }

        bool LiveAlbumShowIncludes(long showId, HashSet<string> titles)
        {
            Dictionary<string, object> show;
            if (!shows.TryGetValue(showId, out show)) return false;
            var songs = Get(show, "songs") as IList;
            var setlist = Get(show, "setlist") as IList;
            return (songs != null && songs.Cast<object>().Any(song => titles.Contains(LiveAlbumTitleKey(song as string)))) ||
                   (setlist != null && setlist.Cast<object>().Any(song =>
                       titles.Contains(LiveAlbumTitleKey(song as string ?? Str(Map(song), "title")))));
        }

        List<LiveAlbumTrack> ReadLiveAlbumTracks(IList tracks, bool plex)
        {
            if (tracks == null || tracks.Count == 0 || tracks.Count > MaxLiveAlbumTracks)
                throw Problem("The live album has an invalid number of tracks.");
            RefreshCatalog();
            var result = new List<LiveAlbumTrack>(tracks.Count);
            foreach (object item in tracks)
            {
                var row = Map(item);
                string title = LiveAlbumLabel(Get(row, "title"));
                var aliases = Get(row, "aliases") as IList;
                var refs = Get(row, "sources") as IList;
                if (aliases == null || aliases.Count > MaxLiveAlbumAliases || refs == null ||
                    refs.Count > MaxLiveAlbumSources)
                    throw Problem("The live album has an invalid recording list.");
                var titles = new HashSet<string>(StringComparer.Ordinal) { LiveAlbumTitleKey(title) };
                foreach (object alias in aliases) titles.Add(LiveAlbumTitleKey(LiveAlbumLabel(alias)));
                titles.Remove("");
                if (titles.Count == 0) throw Problem("The live album has an invalid title.");

                var candidates = new List<SourceRef>(refs.Count);
                var usedSourceIds = new HashSet<long>();
                foreach (object value in refs)
                {
                    var candidate = Map(value);
                    long sourceId = LiveAlbumInteger(candidate, "sourceId"), showId = LiveAlbumInteger(candidate, "showId");
                    SourceRef source;
                    if (sourceId <= 0 || sourceId > MaxLiveAlbumID || showId <= 0 || showId > MaxLiveAlbumID ||
                        !sources.TryGetValue(sourceId, out source) || (!plex && !source.onDrive) || source.showId != showId ||
                        source.date != Get(candidate, "date") as string || source.version <= 0 ||
                        !Regex.IsMatch(source.versionLabel, @"^V\.[0-9]{1,3}\z") ||
                        source.version != LiveAlbumInteger(candidate, "version") ||
                        !usedSourceIds.Add(sourceId) || !LiveAlbumShowIncludes(showId, titles)) continue;
                    candidates.Add(source);
                }
                result.Add(new LiveAlbumTrack { Title = title, Titles = titles, Candidates = candidates });
            }
            return result;
        }

        void SendLiveAlbum(LiveAlbumWork job, string status)
        {
            Send("macLiveAlbumState", new { requestId = job.RequestId, status, completed = job.Completed,
                total = job.Total, entries = status == "cancelled" ? new object[0] : job.Entries.ToArray() });
        }

        void CancelLiveAlbum(long? requestId = null, bool plexOnly = false)
        {
            lock (liveAlbumGate)
            {
                var inventory = liveAlbumInventory;
                if (inventory != null && (!requestId.HasValue || requestId.Value == inventory.RequestId))
                {
                    liveAlbumInventory = null;
                    Send("macLiveAlbumState", new { requestId = inventory.RequestId, status = "cancelled" });
                }
                var job = activeLiveAlbum;
                if (job == null || (plexOnly && !job.Plex) || (requestId.HasValue && requestId.Value != job.RequestId)) return;
                activeLiveAlbum = null;
                SendLiveAlbum(job, "cancelled");
                job.Stop.Cancel();
            }
        }

        async Task ScanLiveAlbumPlex(Dictionary<string, object> body)
        {
            long requestId = LiveAlbumInteger(body, "requestId");
            if (requestId <= 0 || requestId > MaxLiveAlbumID) return;
            CancelLiveAlbum();
            string serverId = Str(body, "serverId"), libraryId = Str(body, "libraryId");
            var server = SelectedCoverageServer(serverId, libraryId);
            using (var stop = CancellationTokenSource.CreateLinkedTokenSource(shutdown.Token))
            {
                var job = new LiveAlbumWork { RequestId = requestId, Plex = true, Stop = stop };
                lock (liveAlbumGate)
                {
                    if (disposed) return;
                    activeLiveAlbum = job;
                }
                try
                {
                    if (server == null) throw Problem("Choose your live Plex music library first.");
                    var result = await ReadPlexCoverage(server, libraryId, stop.Token, true);
                    lock (liveAlbumGate)
                    {
                        if (job != activeLiveAlbum || stop.IsCancellationRequested) return;
                        activeLiveAlbum = null;
                        if (server != SelectedCoverageServer(serverId, libraryId) || result.Status == "unavailable" ||
                            (result.Status == "partial" && result.Matches.Length == 0))
                        {
                            SendLiveAlbum(job, "unavailable");
                            return;
                        }
                        liveAlbumInventory = new LiveAlbumPlexInventory
                        {
                            RequestId = requestId, Server = server, LibraryId = libraryId, Recordings = result.Recordings
                        };
                        Send("macLiveAlbumState", new { requestId, status = "inventory", matches = result.Matches });
                    }
                }
                catch (Exception)
                {
                    lock (liveAlbumGate)
                    {
                        if (job == activeLiveAlbum && !stop.IsCancellationRequested) SendLiveAlbum(job, "unavailable");
                    }
                }
                finally
                {
                    lock (liveAlbumGate)
                    {
                        if (job == activeLiveAlbum) activeLiveAlbum = null;
                    }
                }
            }
        }

        LiveAlbumPlexInventory TakeLiveAlbumInventory(Dictionary<string, object> body)
        {
            lock (liveAlbumGate)
            {
                var inventory = liveAlbumInventory;
                if (inventory == null || inventory.RequestId != LiveAlbumInteger(body, "requestId") ||
                    inventory.LibraryId != Str(body, "libraryId") ||
                    inventory.Server != SelectedCoverageServer(Str(body, "serverId"), inventory.LibraryId)) return null;
                liveAlbumInventory = null;
                return inventory;
            }
        }

        async Task<List<MediaTrack>> LiveAlbumManifest(SourceRef source, CancellationToken cancellation)
        {
            using (var timeout = CancellationTokenSource.CreateLinkedTokenSource(cancellation))
            {
                timeout.CancelAfter(TimeSpan.FromSeconds(7));
                try { return await Archive(source, timeout.Token); }
                catch (Exception error)
                {
                    if (!(error is InvalidDataException || error is HttpRequestException || error is IOException ||
                          error is ArgumentException || error is InvalidOperationException ||
                          error is OperationCanceledException)) throw;
                    return null;
                }
            }
        }

        async Task PlayLiveAlbum(Dictionary<string, object> body, long request, LiveAlbumPlexInventory inventory)
        {
            long requestId = LiveAlbumInteger(body, "requestId");
            if (request <= 0 || requestId <= 0 || requestId > MaxLiveAlbumID)
                throw Problem("The live album request is invalid.");
            var rawTracks = Get(body, "tracks") as IList;
            string provider = Str(body, "provider");
            bool plex = provider == "plex";
            using (var stop = CancellationTokenSource.CreateLinkedTokenSource(shutdown.Token))
            {
                var job = new LiveAlbumWork { RequestId = requestId, Plex = plex, Stop = stop };
                lock (liveAlbumGate)
                {
                    if (disposed || request != latestRequest) return;
                    activeLiveAlbum = job;
                }
                try
                {
                    if (provider != "" && provider != "tdp" && !plex)
                        throw Problem("Choose a supported live album source.");
                    if (plex && inventory == null) throw Problem("Scan your selected live Plex library first.");
                    string title = LiveAlbumLabel(Get(body, "albumTitle"));
                    var plan = ReadLiveAlbumTracks(rawTracks, plex);
                    lock (liveAlbumGate)
                    {
                        if (job != activeLiveAlbum) return;
                        job.Total = plan.Count;
                        SendLiveAlbum(job, "preparing");
                    }
                    stop.CancelAfter(TimeSpan.FromSeconds(75));
                    var cache = new Dictionary<Tuple<string, int>, List<MediaTrack>>();
                    var usedTracks = new HashSet<Uri>();
                    var playable = new List<MediaTrack>();
                    for (int index = 0; index < plan.Count && !stop.IsCancellationRequested; index++)
                    {
                        LiveAlbumTrack slot = plan[index];
                        MediaTrack selected = null;
                        SourceRef selectedSource = null;
                        foreach (var source in slot.Candidates)
                        {
                            if (stop.IsCancellationRequested) break;
                            var key = Tuple.Create(source.date, source.version);
                            List<MediaTrack> manifest;
                            if (!cache.TryGetValue(key, out manifest))
                            {
                                if (cache.Count >= MaxLiveAlbumManifests) continue;
                                if (plex)
                                    inventory.Recordings.TryGetValue(key, out manifest);
                                else
                                    manifest = await LiveAlbumManifest(source, stop.Token);
                                cache.Add(key, manifest);
                            }
                            if (manifest == null || stop.IsCancellationRequested) continue;
                            var matches = manifest.Where(track => slot.Titles.Contains(LiveAlbumTitleKey(track.title))).Take(2).ToArray();
                            if (matches.Length != 1 || !usedTracks.Add(matches[0].remote)) continue;
                            selected = matches[0];
                            selectedSource = source;
                            break;
                        }
                        lock (liveAlbumGate)
                        {
                            if (job != activeLiveAlbum) return;
                            if (selected != null)
                            {
                                playable.Add(new MediaTrack { number = index + 1, title = slot.Title,
                                    durationSeconds = selected.durationSeconds, remote = selected.remote, mime = selected.mime,
                                    token = selected.token, directMp4 = selected.directMp4 });
                                job.Entries.Add(new { index, showId = selectedSource.showId, sourceId = selectedSource.sourceId });
                            }
                            job.Completed++;
                            if (job.Completed < job.Total) SendLiveAlbum(job, "preparing");
                        }
                    }
                    lock (liveAlbumGate)
                    {
                        if (job != activeLiveAlbum || disposed || request != latestRequest) return;
                        if (playable.Count == 0)
                            throw Problem(plex ? "No playable album tracks could be matched in your Plex library." :
                                "No album tracks could be matched to playable archive streams.");
                        Queue(request, title, plex ? "plex" : "archive", playable, 0);
                        SendLiveAlbum(job, "ready");
                    }
                }
                catch
                {
                    lock (liveAlbumGate)
                    {
                        if (job != activeLiveAlbum) return;
                        SendLiveAlbum(job, "unavailable");
                    }
                    throw;
                }
                finally
                {
                    lock (liveAlbumGate)
                    {
                        if (job == activeLiveAlbum) activeLiveAlbum = null;
                    }
                }
            }
        }
    }
}
