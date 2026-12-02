using System;
using System.Collections.Generic;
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
        internal static readonly string[] StudioTitles = { "Opiate", "Undertow", "Ænima", "Salival", "Lateralus", "10,000 Days", "Fear Inoculum", "Opiate²" };
        sealed class StudioAlbum
        {
            public string Id, Title;
            public Dictionary<string, object> Original;
        }
        sealed class StudioTrackRecord
        {
            public string Id, Title, Format, Codec;
            public long Disc, Number, BitDepth, SampleRate;
            public double? DurationSeconds;
            public MediaTrack Track;
        }
        sealed class StudioTracklist
        {
            public List<StudioTrackRecord> Records;
            public string PlaybackIssue;
        }
        object studioDetail = new { };
        void StudioDetail(StudioAlbum album, StudioTracklist tracklist)
        {
            studioDetail = new { editionId = album.Id, title = album.Title, playbackIssue = tracklist.PlaybackIssue ?? "",
                tracks = tracklist.Records.Select((r, index) => new { index, id = r.Id, disc = r.Disc, number = r.Number,
                    title = r.Title, durationSeconds = r.DurationSeconds, format = r.Format, codec = r.Codec,
                    bitDepth = r.BitDepth > 0 && r.BitDepth <= 64 ? (long?)r.BitDepth : null,
                    sampleRate = r.SampleRate > 0 && r.SampleRate <= 768000 ? (long?)r.SampleRate : null }).ToArray() };
        }
        readonly Dictionary<string, Server> studioServers = new Dictionary<string, Server>();
        List<Section> studioSections = new List<Section>();
        List<StudioAlbum> studioAlbums = new List<StudioAlbum>();
        string studioServer = "", studioSection = "", studioMessage = "Sign in through Plex, then refresh album servers.";
        bool studioBusy, studioScanComplete;
        CancellationTokenSource studioJob;

        internal static List<T> StudioShuffle<T>(IEnumerable<T> source, Random random)
        {
            var copy = source.ToList();
            for (int i = copy.Count - 1; i > 0; i--) {
                int j = random.Next(i + 1); T item = copy[i]; copy[i] = copy[j]; copy[j] = item;
            }
            return copy;
        }
        internal static string StudioCanonical(string raw)
        {
            var value = (raw ?? "").Trim().ToLowerInvariant().Replace("æ", "ae");
            var aliases = new[] { "opiate²", "opiate2", "opiate^2", "10,000 days", "10000 days", "fear inoculum", "lateralus", "undertow", "aenima", "salival", "opiate" };
            var mapped = new[] { "Opiate²", "Opiate²", "Opiate²", "10,000 Days", "10,000 Days", "Fear Inoculum", "Lateralus", "Undertow", "Ænima", "Salival", "Opiate" };
            for (int i = 0; i < aliases.Length; i++)
                if (value == aliases[i] || (value.StartsWith(aliases[i] + " (", StringComparison.Ordinal) && value.EndsWith(")", StringComparison.Ordinal)) ||
                    (value.StartsWith(aliases[i] + " [", StringComparison.Ordinal) && value.EndsWith("]", StringComparison.Ordinal))) return mapped[i];
            return null;
        }
        string StudioKey(string item, string kind)
        {
            return "studio." + kind + "." + Convert.ToBase64String(Encoding.UTF8.GetBytes(Json().Serialize(new[] { studioServer, studioSection, item })));
        }
        string StudioTitle(StudioAlbum album)
        {
            string manual = Pref(StudioKey(album.Id, "match"));
            return StudioTitles.Contains(manual) ? manual : StudioCanonical(album.Title);
        }
        string StudioPreferred(string title)
        {
            var group = studioAlbums.Where(a => StudioTitle(a) == title).OrderBy(a => a.Id, StringComparer.Ordinal).ToList();
            string preferred = Pref(StudioKey(title, "preferred"));
            return group.Any(a => a.Id == preferred) ? preferred : group.Select(a => a.Id).FirstOrDefault();
        }
        void StudioState()
        {
            Send("macStudioState", new {
                connected = ValidToken(account), scanComplete = studioScanComplete,
                coverRevision = Interlocked.Read(ref studioCoverRevision),
                busy = studioBusy, message = studioMessage, detail = studioDetail, serverId = studioServer, libraryId = studioSection,
                servers = studioServers.Values.OrderBy(s => s.Name).Select(s => new { id = s.Id, name = s.Name }).ToArray(),
                libraries = studioSections.Select(s => new { s.id, s.name }).ToArray(),
                editions = studioAlbums.Select(a => new { id = a.Id, originalTitle = a.Title, canonical = StudioTitle(a) ?? "",
                    preferred = StudioTitle(a) != null && StudioPreferred(StudioTitle(a)) == a.Id,
                    hasCover = StudioCoverPath(a.Id, Str(a.Original, "thumb")) != null }).ToArray()
            });
        }
        void ClearStudioScan()
        {
            InvalidateStudioCovers();
            studioAlbums.Clear(); studioDetail = new { }; studioScanComplete = false;
        }
        void ResetStudio()
        {
            if (studioJob != null) studioJob.Cancel();
            studioServers.Clear(); studioSections.Clear(); ClearStudioScan();
            studioServer = studioSection = ""; studioBusy = false;
            studioMessage = "Refresh album servers after signing in through Plex.";
            StudioState();
        }
        Server StudioServer()
        {
            Server server;
            if (!studioServers.TryGetValue(studioServer, out server)) throw Problem("Choose an album server first.");
            return server;
        }
        async Task StudioLoadServers(CancellationToken ct)
        {
            if (!ValidToken(account)) throw Problem("Sign in through Plex first.");
            var entries = Rows(await FetchPlex(HttpMethod.Get, new Uri("https://clients.plex.tv/api/v2/resources?includeHttps=1&includeRelay=1&includeIPv6=1"), account, ct));
            var fresh = new Dictionary<string, Server>();
            foreach (var row in entries.Take(100))
            {
                string id = Str(row, "clientIdentifier"), secret = Str(row, "accessToken");
                if (!Str(row, "provides").Split(',').Any(x => x.Trim() == "server") || !ValidToken(secret) || !Regex.IsMatch(id, @"^[A-Za-z0-9._-]{1,200}\z")) continue;
                var bases = Rows(Get(row, "connections")).Take(32).OrderBy(r => Object.Equals(Get(r, "relay"), true) ? 2 : Object.Equals(Get(r, "local"), true) ? 0 : 1)
                    .Select(r => SecureBase(Str(r, "uri"))).Where(u => u != null).Distinct().ToList();
                if (bases.Count > 0) fresh[id] = new Server { Id = id, Name = Str(row, "name"), Token = secret, Bases = bases };
            }
            ct.ThrowIfCancellationRequested();
            studioServers.Clear(); foreach (var kv in fresh) studioServers[kv.Key] = kv.Value;
            studioSections.Clear(); ClearStudioScan(); studioSection = "";
            studioServer = fresh.ContainsKey(Pref("studio.server")) ? Pref("studio.server") : fresh.Keys.OrderBy(x => x).FirstOrDefault() ?? "";
            if (studioServer != "") await StudioLoadSections(ct);
            else studioMessage = "No secure Plex servers found.";
        }
        async Task StudioLoadSections(CancellationToken ct)
        {
            var server = StudioServer();
            var list = await WithServer(server, async uri => {
                var container = Map(Get(Map(await FetchPlex(HttpMethod.Get, new Uri(uri, "/library/sections"), server.Token, ct)), "MediaContainer"));
                return Rows(Get(container, "Directory")).Where(r => Str(r, "type") == "artist" && Regex.IsMatch(Str(r, "key"), @"^[1-9]\d{0,18}\z"))
                    .Select(r => new Section { id = Str(r, "key"), name = Str(r, "title") }).OrderBy(s => s.name).ToList();
            }, ct);
            ct.ThrowIfCancellationRequested();
            studioSections = list; ClearStudioScan();
            string preferred = Pref("studio.library." + server.Id);
            studioSection = list.Any(s => s.id == preferred) ? preferred : list.Count == 1 ? list[0].id : "";
            studioMessage = "Choose an album library, then refresh albums.";
        }
        static List<Dictionary<string, object>> StudioRows(object result, string section)
        {
            var container = Map(Get(Map(result), "MediaContainer"));
            if (container.Count == 0) throw Problem("Plex returned invalid album results.");
            if (container.ContainsKey("librarySectionID") && Str(container, "librarySectionID") != section) throw Problem("Plex returned a different music library.");
            var rows = Rows(Get(container, "Metadata")).ToList();
            if (rows.Count > 2000) throw Problem("Plex returned too many album results.");
            return rows.Where(r => !r.ContainsKey("librarySectionID") || Str(r, "librarySectionID") == section).ToList();
        }
        async Task<List<StudioAlbum>> StudioReadAlbums(Server server, CancellationToken ct)
        {
            string section = studioSection;
            return await WithServer(server, async uri => {
                var albums = new List<StudioAlbum>(); var seen = new HashSet<string>();
                for (int start = 0; start < 20000; )
                {
                    var result = await FetchPlex(HttpMethod.Get, new Uri(uri, "/library/sections/" + section + "/all?type=9&X-Plex-Container-Start=" + start + "&X-Plex-Container-Size=200"), server.Token, ct, 8 * 1024 * 1024);
                    var container = Map(Get(Map(result), "MediaContainer"));
                    var rows = StudioRows(result, section);
                    int count = Rows(Get(container, "Metadata")).Count();
                    if (container.ContainsKey("offset") && Num(container, "offset") != start) throw Problem("Plex returned an unexpected album page.");
                    foreach (var row in rows)
                    {
                        if (Str(row, "type") != "album" || !new[] { "parentTitle", "albumArtist" }.Any(k => String.Equals(Str(row, k).Trim(), "TOOL", StringComparison.OrdinalIgnoreCase))) continue;
                        string id = Str(row, "ratingKey"), title = Str(row, "title");
                        if (!Regex.IsMatch(id, @"^\d{1,20}\z") || title.Length == 0 || title.Length > 300) continue;
                        if (!seen.Add(id)) throw Problem("Plex repeated an album page; refresh was not applied.");
                        albums.Add(new StudioAlbum { Id = id, Title = title, Original = row });
                    }
                    long total = container.ContainsKey("totalSize") ? Num(container, "totalSize") : -1;
                    if (count == 0) { if (total > start) throw Problem("Plex returned an incomplete album list."); return albums; }
                    if (total >= 0 ? start + count >= total : count < 200) return albums;
                    start += count;
                }
                throw Problem("This music library exceeds the studio scan limit; choose a smaller library.");
            }, ct);
        }
        async Task<StudioTracklist> StudioTracks(Server server, StudioAlbum album, CancellationToken ct)
        {
            string section = studioSection;
            return await WithServer(server, async uri => {
                var result = await FetchPlex(HttpMethod.Get, new Uri(uri, "/library/metadata/" + album.Id + "/children"), server.Token, ct, 8 * 1024 * 1024);
                var container = Map(Get(Map(result), "MediaContainer"));
                var rows = StudioRows(result, section);
                if (Rows(Get(container, "Metadata")).Count() != rows.Count || Num(container, "totalSize") > rows.Count || rows.Count == 0 || rows.Count > 250) throw Problem("Plex returned an incomplete or oversized album tracklist.");
                var identities = new HashSet<string>(); var positions = new HashSet<string>();
                var ordered = new List<StudioTrackRecord>();
                string playbackIssue = null;
                foreach (var row in rows)
                {
                    string id = Str(row, "ratingKey"), title = Str(row, "title");
                    long disc = row.ContainsKey("parentIndex") ? Num(row, "parentIndex") : 1, number = Num(row, "index");
                    if (Str(row, "type") != "track" || Str(row, "parentRatingKey") != album.Id || !Regex.IsMatch(id, @"^\d{1,20}\z") || !identities.Add(id) ||
                        String.IsNullOrWhiteSpace(title) || title.Length > 300) throw Problem("The studio album contains invalid rows or duplicate tracks.");
                    if (number < 1 || disc < 1 || !positions.Add(disc + ":" + number))
                        playbackIssue = playbackIssue ?? "The album has missing or duplicate track positions. Check its Plex metadata.";
                    var media = Rows(Get(row, "Media")).FirstOrDefault();
                    var parts = Rows(Get(Map(media), "Part")).ToList();
                    string path = Str(Map(parts.FirstOrDefault()), "key"), mime;
                    string extension = PartPath(path) ? Path.GetExtension(path).ToLowerInvariant() : "";
                    Types.TryGetValue(extension, out mime);
                    long duration = Num(row, "duration");
                    string codec = Str(Map(media), "audioCodec");
                    var record = new StudioTrackRecord { Id = id, Title = title, Disc = Math.Max(0, disc), Number = Math.Max(0, number),
                        Format = mime == null ? "" : extension.TrimStart('.'), Codec = codec.Length <= 30 ? codec : "",
                        BitDepth = Num(Map(media), "bitDepth"), SampleRate = Num(Map(media), "audioSampleRate"),
                        DurationSeconds = duration > 0 && duration <= 86400000 ? (double?)duration / 1000 : null };
                    ordered.Add(record);
                    if (parts.Count != 1) playbackIssue = playbackIssue ?? "The album contains a missing or multi-part audio file.";
                    else if (mime == null) playbackIssue = playbackIssue ?? "The album track format or media path is unsupported.";
                    else if (duration < 0 || duration > 86400000) playbackIssue = playbackIssue ?? "Invalid album track duration.";
                    else record.Track = new MediaTrack { title = title, remote = new Uri(uri, path), token = server.Token,
                        mime = mime, directMp4 = mime == "audio/mp4" && new[] { "aac", "mp3", "flac", "opus" }.Contains(codec.ToLowerInvariant()),
                        durationSeconds = record.DurationSeconds };
                }
                var tracks = ordered.OrderBy(x => x.Disc > 0 ? x.Disc : long.MaxValue)
                    .ThenBy(x => x.Number > 0 ? x.Number : long.MaxValue).ToList();
                if (playbackIssue == null)
                    for (int i = 0; i < tracks.Count; i++) tracks[i].Track.number = i + 1;
                return new StudioTracklist { Records = tracks, PlaybackIssue = playbackIssue };
            }, ct);
        }
        async Task StudioAction(Dictionary<string, object> p, long request)
        {
            string action = Str(p, "action");
            if (action == "studioCancel") { CancelStudioCovers(); if (studioJob != null) studioJob.Cancel(); studioBusy = false; StudioState(); return; }
            if (action == "studioStatus") { StudioState(); return; }
            if (action == "studioCover") { await StudioCover(p); return; }
            if (studioBusy) {
                if (request != 0) Send("windowsMediaReply", new { request, error = "Albums are busy; wait for the current request." });
                return;
            }
            if ((action == "studioServer" && studioServer != "" && studioServer == Str(p, "serverId")) ||
                (action == "studioLibrary" && studioSection != "" && studioSection == Str(p, "libraryId"))) return;
            var job = CancellationTokenSource.CreateLinkedTokenSource(shutdown.Token); studioJob = job; var ct = job.Token;
            StudioAlbum inspecting = null;
            studioBusy = true; studioMessage = "Loading TOOL albums and Salival…"; StudioState();
            try
            {
                if (action == "studioServers") await StudioLoadServers(ct);
                else if (action == "studioServer") {
                    string id = Str(p, "serverId"); if (!studioServers.ContainsKey(id)) throw Problem("Choose an available album server.");
                    studioServer = id; studioSection = ""; studioSections.Clear(); ClearStudioScan();
                    plexPrefs["studio.server"] = id; SavePrefs(); await StudioLoadSections(ct);
                }
                else if (action == "studioLibrary") {
                    string id = Str(p, "libraryId"); if (!studioSections.Any(s => s.id == id)) throw Problem("Choose an available album library.");
                    studioSection = id; ClearStudioScan(); plexPrefs["studio.library." + studioServer] = id; SavePrefs(); studioMessage = "Refresh albums to browse this library.";
                }
                else if (action == "studioRefresh") {
                    if (!studioSections.Any(s => s.id == studioSection)) throw Problem("Choose an album music library first.");
                    var fresh = await StudioReadAlbums(StudioServer(), ct); ct.ThrowIfCancellationRequested();
                    InvalidateStudioCovers();
                    studioAlbums = fresh; studioDetail = new { }; studioScanComplete = true; studioMessage = fresh.Count + " TOOL editions found.";
                }
                else if (action == "studioMatch" || action == "studioPrefer" || action == "studioPlay" || action == "studioTracks") {
                    var album = studioAlbums.FirstOrDefault(a => a.Id == Str(p, "editionId")); if (album == null) throw Problem("Refresh albums to select this edition.");
                    string title = Str(p, "title");
                    if (action == "studioMatch") {
                        if (title != "" && !StudioTitles.Contains(title)) throw Problem("Choose a canonical release.");
                        if (title == "") plexPrefs.Remove(StudioKey(album.Id, "match")); else plexPrefs[StudioKey(album.Id, "match")] = title;
                        SavePrefs(); studioMessage = "Album display match saved.";
                    } else if (action == "studioPrefer") {
                        if (StudioTitle(album) != title) throw Problem("That edition belongs to a different release.");
                        plexPrefs[StudioKey(title, "preferred")] = album.Id; SavePrefs(); studioMessage = "Preferred edition saved.";
                    } else {
                        if (action == "studioTracks") inspecting = album;
                        bool shuffle = Object.Equals(Get(p, "shuffle"), true);
                        if (shuffle && p.ContainsKey("trackIndex")) throw Problem("Choose shuffle or a starting track.");
                        long start = Num(p, "trackIndex");
                        if (p.ContainsKey("trackIndex") && !Regex.IsMatch(Str(p, "trackIndex"), @"^(0|[1-9]\d{0,2})\z")) throw Problem("Choose a valid album track.");
                        studioDetail = new { };
                        var tracklist = await StudioTracks(StudioServer(), album, ct); ct.ThrowIfCancellationRequested();
                        var tracks = tracklist.Records;
                        if (start < 0 || start >= tracks.Count || (p.ContainsKey("trackIndex") && tracks[(int)start].Id != Str(p, "trackId")))
                            throw Problem("That tracklist has changed. Refresh the album tracks before playing.");
                        StudioDetail(album, tracklist);
                        if (action == "studioTracks") studioMessage = tracks.Count + " tracks · " + album.Title;
                        else {
                            if (tracklist.PlaybackIssue != null) throw Problem(tracklist.PlaybackIssue);
                            var queue = shuffle ? StudioShuffle(tracks, new Random()) : tracks;
                            Queue(request, album.Title, "plex", queue.Select(t => t.Track).ToList(), (int)start, "studio");
                            studioMessage = "Playing " + album.Title + ".";
                        }
                    }
                }
            }
            catch (OperationCanceledException) {
                if (!ct.IsCancellationRequested) throw;
                if (request != 0 && request == latestRequest) Send("windowsMediaReply", new { request, error = "Album playback canceled." });
            }
            catch (Exception e) {
                if (!ct.IsCancellationRequested) {
                    studioMessage = Message(e);
                    if (inspecting != null) studioDetail = new { editionId = inspecting.Id, title = inspecting.Title, error = studioMessage };
                    if (request != 0 && request == latestRequest) Send("windowsMediaReply", new { request, error = studioMessage });
                }
            }
            finally {
                if (studioJob == job) { studioJob = null; studioBusy = false; StudioState(); }
                job.Dispose();
            }
        }
    }
}
