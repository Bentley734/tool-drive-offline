using System;
using System.Collections;
using System.Collections.Generic;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Net.Http;
using System.Text.RegularExpressions;
using System.Threading;
using System.Threading.Tasks;

namespace ToolDriveOffline
{
    internal sealed partial class WindowsMediaService
    {
        const int PlexCoveragePageSize = 200, PlexCoverageTrackLimit = 20000, PlexCoverageSeconds = 60;
        CancellationTokenSource plexCoverageJob;
        long plexCoverageRequest;

        sealed class PlexCoverageRecording
        {
            public string date { get; set; }
            public int version { get; set; }
        }

        sealed class PlexCoverageResult
        {
            public readonly string Status;
            public readonly PlexCoverageRecording[] Matches;

            public readonly Dictionary<Tuple<string, int>, List<MediaTrack>> Recordings;

            public PlexCoverageResult(string status, IEnumerable<Candidate> candidates, bool keepRecordings = false)
            {
                Status = status;
                var groups = candidates.GroupBy(track => new { track.date, track.version, track.album })
                    .Select(group => group.ToList()).Where(PlayablePlexGroup)
                    .GroupBy(group => Tuple.Create(group[0].date, group[0].version)).ToList();
                Matches = groups.Select(group => group.Key)
                    .OrderBy(key => key.Item1, StringComparer.Ordinal).ThenBy(key => key.Item2)
                    .Select(key => new PlexCoverageRecording { date = key.Item1, version = key.Item2 })
                    .ToArray();
                if (keepRecordings)
                {
                    Recordings = groups.ToDictionary(group => group.Key, group => group
                        .OrderByDescending(list => list.Count(track => track.hierarchy)).ThenByDescending(list => list.Count)
                        .ThenBy(list => list[0].album, StringComparer.Ordinal).First()
                        .Select(track => track.track).ToList());
                }
            }
        }

        static bool BelongsToCoverageSection(Dictionary<string, object> row, string section)
        {
            return !row.ContainsKey("librarySectionID") || Str(row, "librarySectionID") == section;
        }

        static bool CoverageInteger(Dictionary<string, object> row, string name, out long value)
        {
            return Int64.TryParse(Str(row, name), NumberStyles.None, CultureInfo.InvariantCulture, out value);
        }

        static bool CoverageFilesVisible(Dictionary<string, object> row)
        {
            var media = Get(row, "Media") as IList;
            if (media == null || media.Count == 0 || media.Count > 16) return false;
            foreach (var item in media)
            {
                var parts = Get(Map(item), "Part") as IList;
                if (parts == null || parts.Count == 0 || parts.Count > 16 ||
                    parts.Cast<object>().Any(part => String.IsNullOrWhiteSpace(Str(Map(part), "file")))) return false;
            }
            return true;
        }

        async Task<PlexCoverageResult> ReadPlexCoverage(Server server, string section, CancellationToken token,
                                                        bool keepRecordings = false)
        {
            var timer = Stopwatch.StartNew();
            return await WithServer(server, async uri =>
            {
                var candidates = new List<Candidate>();
                var seen = new HashSet<string>(StringComparer.Ordinal);
                long? expectedTotal = null;
                int start = 0;
                bool totalVerified = true;
                bool filesVisible = true;
                var partial = new Func<PlexCoverageResult>(() =>
                    new PlexCoverageResult(start == 0 ? "unavailable" : "partial", candidates, keepRecordings));
                while (start < PlexCoverageTrackLimit)
                {
                    token.ThrowIfCancellationRequested();
                    int seconds = (int)Math.Ceiling(PlexCoverageSeconds - timer.Elapsed.TotalSeconds);
                    if (seconds < 1)
                    {
                        if (start == 0) throw Problem("The Plex scan reached its time limit.");
                        return partial();
                    }
                    var path = "/library/sections/" + section + "/all?type=10&includeMedia=1" +
                        "&X-Plex-Container-Start=" + start.ToString(CultureInfo.InvariantCulture) +
                        "&X-Plex-Container-Size=" + PlexCoveragePageSize.ToString(CultureInfo.InvariantCulture);
                    object response;
                    try
                    {
                        response = await FetchPlex(HttpMethod.Get, new Uri(uri, path), server.Token,
                            token, 8 * 1024 * 1024, Math.Min(12, seconds));
                    }
                    catch (Exception error)
                    {
                        token.ThrowIfCancellationRequested();
                        if (start == 0 || !(error is HttpRequestException || error is OperationCanceledException ||
                            error is InvalidOperationException || error is ArgumentException || error is InvalidDataException)) throw;
                        return partial();
                    }
                    var container = Map(Get(Map(response), "MediaContainer"));
                    if (container.Count == 0 || !BelongsToCoverageSection(container, section)) return partial();
                    var rawRows = Get(container, "Metadata") as IList;
                    if (rawRows == null && container.ContainsKey("Metadata")) return partial();
                    int count = rawRows == null ? 0 : rawRows.Count;
                    if (count > PlexCoveragePageSize || start + count > PlexCoverageTrackLimit) return partial();
                    long offset, size;
                    if ((container.ContainsKey("offset") &&
                         (!CoverageInteger(container, "offset", out offset) || offset != start)) ||
                        (container.ContainsKey("size") &&
                         (!CoverageInteger(container, "size", out size) || size != count))) return partial();
                    if (rawRows == null && !container.ContainsKey("size")) return partial();
                    long total;
                    if (container.ContainsKey("totalSize"))
                    {
                        if (!CoverageInteger(container, "totalSize", out total) || total < start + count ||
                            (expectedTotal.HasValue && total != expectedTotal.Value)) return partial();
                        expectedTotal = total;
                    }
                    else totalVerified = false;

                    var rows = Rows(rawRows).ToList();
                    var pageKeys = new HashSet<string>(StringComparer.Ordinal);
                    if (rows.Count != count || rows.Any(row =>
                    {
                        string key = Str(row, "ratingKey");
                        return Str(row, "type") != "track" || !BelongsToCoverageSection(row, section) ||
                            !Regex.IsMatch(key, @"^[0-9]{1,20}\z") || seen.Contains(key) || !pageKeys.Add(key);
                    })) return partial();
                    seen.UnionWith(pageKeys);
                    candidates.AddRange(Candidates(rows, null, null, uri, server.Token));
                    filesVisible &= rows.All(CoverageFilesVisible);
                    start += count;
                    if (expectedTotal == start)
                        return new PlexCoverageResult(totalVerified && filesVisible ? "complete" : "partial", candidates, keepRecordings);
                    if (count == 0 || (!expectedTotal.HasValue && count < PlexCoveragePageSize))
                        return new PlexCoverageResult("partial", candidates, keepRecordings);
                }
                return partial();
            }, token);
        }

        void CancelPlexCoverage(long? requestId = null)
        {
            if (plexCoverageJob == null || (requestId.HasValue && requestId.Value != plexCoverageRequest)) return;
            var job = plexCoverageJob;
            plexCoverageJob = null;
            plexCoverageRequest = 0;
            job.Cancel();
        }

        void InvalidatePlexCoverage()
        {
            CancelLiveAlbum(plexOnly: true);
            if (plexCoverageJob == null) return;
            long requestId = plexCoverageRequest;
            CancelPlexCoverage();
            SendPlexCoverage(requestId, selectedServer, selectedSection,
                new PlexCoverageResult("idle", new Candidate[0]));
        }

        void SendPlexCoverage(long requestId, string serverId, string libraryId, PlexCoverageResult result)
        {
            Send("macPlexCoverageState", new { requestId, serverId, libraryId,
                status = result.Status, matches = result.Matches });
        }

        Server SelectedCoverageServer(string serverId, string libraryId)
        {
            Server server;
            return account.Length != 0 && phase != "connecting" && !loadingSections &&
                serverId == selectedServer && libraryId == selectedSection &&
                servers.TryGetValue(serverId, out server) && sections.Any(section => section.id == libraryId)
                ? server : null;
        }

        async Task ScanPlexCoverage(Dictionary<string, object> body)
        {
            long requestId = Num(body, "requestId");
            if (requestId <= 0 || requestId > 9007199254740991L) return;
            string serverId = Str(body, "serverId"), libraryId = Str(body, "libraryId");
            var server = SelectedCoverageServer(serverId, libraryId);
            var unavailable = new PlexCoverageResult("unavailable", new Candidate[0]);
            if (server == null)
            {
                SendPlexCoverage(requestId, serverId, libraryId, unavailable);
                return;
            }
            CancelPlexCoverage();
            var job = CancellationTokenSource.CreateLinkedTokenSource(shutdown.Token);
            plexCoverageJob = job;
            plexCoverageRequest = requestId;
            try
            {
                var result = await ReadPlexCoverage(server, libraryId, job.Token);
                if (plexCoverageJob == job && !job.IsCancellationRequested)
                    SendPlexCoverage(requestId, serverId, libraryId, result);
            }
            catch (Exception)
            {
                if (plexCoverageJob == job && !job.IsCancellationRequested)
                    SendPlexCoverage(requestId, serverId, libraryId, unavailable);
            }
            finally
            {
                if (plexCoverageJob == job)
                {
                    plexCoverageJob = null;
                    plexCoverageRequest = 0;
                }
                job.Dispose();
            }
        }
    }
}
