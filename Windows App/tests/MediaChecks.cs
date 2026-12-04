using System;
using System.Collections.Concurrent;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Imaging;
using System.IO;
using System.IO.Compression;
using System.Linq;
using System.Net;
using System.Net.Http;
using System.Net.Http.Headers;
using System.Text;
using System.Threading;
using System.Threading.Tasks;
using System.Web.Script.Serialization;

namespace ToolDriveOffline
{
    // This fixture exercises the same host message and media resource entry
    // points as WebView2, without a Plex account or a public archive connection.
    static class MediaChecks
    {
        const string Date = "2024-02-03", MediaBase = "https://fixture.plex.direct:32400";
        const long Show = 2024020301, Source = 2765;
        static readonly JavaScriptSerializer json = new JavaScriptSerializer();
        static string Catalog
        {
            get {
                return json.Serialize(new { shows = new[] {
                    new { id = Show, date = Date, venue = "Paycom Center",
                          sources = new[] { new { id = Source, status = "OTD", version = "V.02" } } }
                } });
            }
        }
        static readonly byte[] audio = new byte[] { 73,  68, 51, 4,  0, 0,   0,  0,  0, 0, 255, 251,
                                                    144, 0,  16, 20, 6, 100, 19, 11, 0, 0, 0,   0 };
        static Dictionary<string, object> Body(object o)
        {
            lock (json) return json.Deserialize<Dictionary<string, object>>(json.Serialize(o));
        }
        static void Check(bool b, string what)
        {
            if (!b)
                throw new Exception(what);
            Console.WriteLine("PASS " + what);
        }
        static byte[] CoverImage(ImageFormat format)
        {
            using (var image = new Bitmap(600, 300))
            using (var graphics = Graphics.FromImage(image))
            using (var bytes = new MemoryStream())
            {
                graphics.Clear(Color.DarkGoldenrod);
                image.Save(bytes, format);
                return bytes.ToArray();
            }
        }
        sealed class Fixture : HttpMessageHandler
        {
            public bool failAudio, breakTransfer, offline, repeatStudioPage, badStudioTrack, missingStudioPosition;
            public byte[] publicSample;
            public string publicListing;
            public int resources, partRequests;
            public string lastPartPath;
            public int coverRequests;
            public int coverageRequests;
            public string coverMode, coverageMode;
            public TaskCompletionSource<bool> coverGate, scanGate, coverageGate;
            static readonly byte[] coverPng = CoverImage(ImageFormat.Png);
            static object CoverageTrack(string id, string partPath, string file, string artist, string album,
                                        bool filesVisible = true, string section = "1", string title = "Private fixture track")
            {
                return new {
                    type = "track", ratingKey = id, title,
                    parentTitle = "Private " + Date, grandparentTitle = artist, parentRatingKey = album,
                    librarySectionID = section, duration = 2000,
                    Media = filesVisible ? new[] { new { Part = new[] { new { key = partPath, file } } } } : null
                };
            }
            HttpResponseMessage CoverageResponse(Uri uri)
            {
                Check(uri.AbsolutePath == "/library/sections/1/all" &&
                    uri.Query.Contains("includeMedia=1") && uri.Query.Contains("X-Plex-Container-Size=200"),
                    "Coverage requests bounded metadata from the selected live music section only");
                Interlocked.Increment(ref coverageRequests);
                if (coverageMode == "empty")
                    return Json(new { MediaContainer = new { totalSize = 0, offset = 0, size = 0 } });
                if (coverageMode == "liveAlbum")
                {
                    const string canonical = "Z:/Private/2024/tool" + Date + ".v";
                    const string other = "Z:/Private/tool" + Date + ".v2";
                    var tracks = new[]
                    {
                        CoverageTrack("601", "/library/parts/601/1/file.mp3",
                            other + ".t01.mp3", "TOOL", "98", title: "Stinkfist"),
                        CoverageTrack("602", "/library/parts/602/1/file.mp3",
                            other + ".t02.mp3", "TOOL", "98", title: "Parabola"),
                        CoverageTrack("603", "/library/parts/603/1/file.mp3",
                            canonical + "2/tool" + Date + ".v2.t01.mp3", "TOOL", "99", title: "STÍNKFIST"),
                        CoverageTrack("604", "/library/parts/604/1/file.mp3",
                            canonical + "2/tool" + Date + ".v2.t02.mp3", "TOOL", "99", title: "Parabol"),
                        CoverageTrack("605", "/library/parts/605/1/file.mp3",
                            canonical + "2/tool" + Date + ".v2.t03.mp3", "TOOL", "99", title: "Ænema"),
                        CoverageTrack("606", "/library/parts/606/1/file.mp3",
                            canonical + "2/tool" + Date + ".v2.t04.mp3", "TOOL", "99", title: "Aenema"),
                        CoverageTrack("607", "/library/parts/607/1/file.mp3",
                            canonical + "3/tool" + Date + ".v3.t01.mp3", "TOOL", "100", title: "Pàrabola"),
                        CoverageTrack("608", "/library/parts/608/../invalid.mp3",
                            canonical + "3/tool" + Date + ".v3.t02.mp3", "TOOL", "100", title: "Ænema")
                    };
                    return Json(new { MediaContainer = new { totalSize = tracks.Length, offset = 0, size = tracks.Length, Metadata = tracks } });
                }
                bool second = uri.Query.Contains("X-Plex-Container-Start=2");
                const string part = "/library/parts/543/1/file.mp3";
                const string stem = "Z:/Private/tool" + Date + ".v";
                var first = new[] {
                    CoverageTrack("504", part, stem + "02.t01.mp3", "TOOL", "99"),
                    CoverageTrack("505", part, stem + "02.t02.mp3", "tool", "99")
                };
                if (coverageMode == "noTotal")
                    return Json(new { MediaContainer = new { offset = 0, size = first.Length, Metadata = first } });
                if (coverageMode == "foreign")
                    return Json(new { MediaContainer = new { totalSize = 2, offset = 0, size = 2,
                        librarySectionID = "2", Metadata = first } });
                if (coverageMode == "truncate" && second)
                    return Json(new { MediaContainer = new { totalSize = 8, offset = 2, size = 0 } });
                if (coverageMode == "repeat" && second)
                    return Json(new { MediaContainer = new { totalSize = 8, offset = 2, size = 2, Metadata = first } });
                if (!second)
                    return Json(new { MediaContainer = new { totalSize = 8, offset = 0, size = 2, Metadata = first } });
                var remaining = new[] {
                    CoverageTrack("506", part, "Z:/Private/2024/tool" + Date + ".v3/tool" + Date + ".v3.t01.mp3", "", "100",
                        filesVisible: coverageMode != "hidden"),
                    CoverageTrack("507", part, stem + "4.t01.mp3", "Another artist", "101"),
                    CoverageTrack("508", "/library/parts/543/../unsafe.mp3", stem + "5.t01.mp3", "TOOL", "102"),
                    CoverageTrack("509", part, stem + "6.t01.mp3", "TOOL", "103"),
                    CoverageTrack("510", part, stem + "6.t01.mp3", "TOOL", "103"),
                    CoverageTrack("511", part, "Z:/Private/Lateralus.mp3", "TOOL", "104")
                };
                return Json(new { MediaContainer = new { totalSize = 8, offset = 2, size = 6,
                    librarySectionID = "1", Metadata = remaining } });
            }
            static async Task<HttpResponseMessage> WaitForResponse(TaskCompletionSource<bool> gate, CancellationToken token,
                                                                  HttpResponseMessage response)
            {
                using (token.Register(() => gate.TrySetCanceled()))
                {
                    try { await gate.Task; token.ThrowIfCancellationRequested(); return response; }
                    catch { response.Dispose(); throw; }
                }
            }
            HttpResponseMessage CoverResponse()
            {
                if (coverMode == "redirect")
                {
                    var redirect = new HttpResponseMessage(HttpStatusCode.Redirect);
                    redirect.Headers.Location = new Uri("https://invalid.example/private-cover");
                    return redirect;
                }
                var content = new ByteArrayContent(coverMode == "malformed" ? new byte[12] : coverPng);
                content.Headers.ContentType = new MediaTypeHeaderValue("image/png");
                if (coverMode == "oversize") content.Headers.ContentLength = 7 * 1024 * 1024;
                return new HttpResponseMessage(HttpStatusCode.OK) { Content = content };
            }
            static HttpResponseMessage Json(object o)
            {
                return new HttpResponseMessage(HttpStatusCode.OK) {
                    Content = new StringContent(json.Serialize(o), Encoding.UTF8, "application/json")
                };
            }
            protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage req,
                                                                   CancellationToken token)
            {
                token.ThrowIfCancellationRequested();
                var uri = req.RequestUri;
                string path = uri.AbsolutePath;
                if (offline)
                    throw new HttpRequestException("Offline fixture");
                HttpResponseMessage res;
                if (uri.Host == "plex.tv" && path == "/api/v2/pins")
                {
                    Check(req.Method == HttpMethod.Post, "Create Plex PIN");
                    res = Json(new { id = 21, code = "signed-in-browser" });
                }
                else if (path == "/api/v2/pins/21")
                    res =
                        Json(new { id = 21, code = "signed-in-browser", authToken = "private-account-test" });
                else if (uri.Host == "clients.plex.tv")
                {
                    ++resources;
                    Check(req.Headers.GetValues("X-Plex-Token").Single() == "private-account-test",
                          "Account credential scoped to Plex resources");
                    res =
                        Json(new[] { new { provides = "server", clientIdentifier = "fixture", name = "Music",
                                           accessToken = "private-server-test",
                                           connections = new[] { new { uri = MediaBase, local = true } } } });
                }
                else if (uri.Host == "fixture.plex.direct")
                {
                    Check(req.Headers.GetValues("X-Plex-Token").Single() == "private-server-test" &&
                              uri.Query.IndexOf("private", StringComparison.Ordinal) < 0,
                          "Server credential sent in native header only");
                    if (path == "/library/sections")
                        res = Json(new { MediaContainer = new {
                            Directory = new[] { new { key = "1", type = "artist", title = "Archive" },
                                                new { key = "2", type = "artist", title = "Music" },
                                                new { key = "3", type = "movie", title = "Film" } }
                        } });
                    else if (path == "/library/sections/1/all" && uri.Query.Contains("type=10&includeMedia=1"))
                    {
                        res = CoverageResponse(uri);
                        var gate = coverageGate;
                        if (gate != null) return WaitForResponse(gate, token, res);
                    }
                    else if (path == "/library/sections/1/all")
                        res = Json(new { MediaContainer = new {
                            Metadata = new[] { new { type = "album", ratingKey = "99", title = "TOOL " + Date,
                                                     librarySectionID = "1" } }
                        } });
                    else if (path == "/library/sections/2/all")
                    {
                        var albums = new[] {
                            new { type = "album", ratingKey = "101", parentTitle = "TOOL", title = "Ænima (pbthal)", librarySectionID = "2", thumb = "/library/metadata/101/thumb/1234" },
                            new { type = "album", ratingKey = "102", parentTitle = "Tool", title = "Ænima [CD]", librarySectionID = "2", thumb = "/library/metadata/102/thumb" },
                            new { type = "album", ratingKey = "103", parentTitle = "TOOL", title = "Salival (HDCD)", librarySectionID = "2", thumb = "/library/metadata/102/thumb" },
                            new { type = "album", ratingKey = "104", parentTitle = "TOOL", title = "Mystery HDCD", librarySectionID = "2", thumb = "https://invalid.example/cover" },
                            new { type = "album", ratingKey = "105", parentTitle = "TOOL", title = "Opiate²", librarySectionID = "2", thumb = "" },
                            new { type = "album", ratingKey = "106", parentTitle = "Other artist", title = "Lateralus", librarySectionID = "2", thumb = "/library/metadata/106/thumb" },
                            new { type = "album", ratingKey = "107", parentTitle = "TOOL", title = "Opiate", librarySectionID = "2", thumb = "/library/metadata/107/thumb" }
                        };
                        bool second = uri.Query.Contains("Start=6");
                        res = Json(new { MediaContainer = new { totalSize = 7, offset = second ? 6 : 0,
                            Metadata = second && !repeatStudioPage ? albums.Skip(6).ToArray() : albums.Take(6).ToArray() } });
                        var gate = scanGate;
                        if (gate != null && !second) return WaitForResponse(gate, token, res);
                    }
                    else if (path == "/library/metadata/101/thumb/1234" || path == "/library/metadata/102/thumb" || path == "/library/metadata/107/thumb")
                    {
                        Check(uri.Scheme == "https" && uri.Query == "" && req.Headers.Accept.Any(accept => accept.MediaType == "image/jpeg"),
                              "Plex cover uses a scoped native HTTPS request");
                        Interlocked.Increment(ref coverRequests);
                        var gate = coverGate;
                        res = CoverResponse();
                        if (gate != null) return WaitForResponse(gate, token, res);
                    }
                    else if (path == "/library/metadata/102/children")
                        res = Json(new { MediaContainer = new { totalSize = 2, Metadata = new[] {
                            new { type = "track", ratingKey = "501", parentRatingKey = badStudioTrack ? "wrong" : "102", parentIndex = 2, index = missingStudioPosition ? 0 : 1, title = "Disc two", duration = 2000,
                                Media = new[] { new { Part = new[] { new { key = "/library/parts/543/1/file.mp3" } } } } },
                            new { type = "track", ratingKey = "502", parentRatingKey = "102", parentIndex = 1, index = 1, title = "Disc one", duration = 2000,
                                Media = new[] { new { Part = new[] { new { key = "/library/parts/544/1/file.mp3" } } } } }
                        } } });
                    else if (path == "/library/metadata/99/children")
                        res = Json(new { MediaContainer = new {
                            Metadata = new[] { new {
                                type = "track", ratingKey = "504", title = "Intro",
                                parentTitle = "TOOL " + Date, grandparentTitle = "TOOL",
                                parentRatingKey = "99", duration = 2000,
                                Media = new[] { new {
                                    Part = new[] { new { key = "/library/parts/543/1/file.mp3",
                                                         file = "Z:/Archive/2024/tool" + Date + ".v2/tool" +
                                                                Date + ".v2.t01.mp3" } }
                                } }
                            } }
                        } });
                    else if (path.StartsWith("/library/parts/"))
                    {
                        partRequests++;
                        lastPartPath = path;
                        Check(req.Headers.Range != null && req.Headers.Range.ToString() == "bytes=2-5",
                              "Plex audio range forwarded");
                        res = new HttpResponseMessage(HttpStatusCode.PartialContent) {
                            Content = new ByteArrayContent(audio.Skip(2).Take(4).ToArray())
                        };
                        res.Content.Headers.ContentRange = new ContentRangeHeaderValue(2, 5, audio.Length);
                    }
                    else
                        throw new Exception("Unexpected fixture path " + path);
                }
                else if (path.EndsWith("/resolve.php"))
                {
                    Check(uri.Query == "?date=" + Date + "&ver=2",
                          "Resolver uses canonical catalog date and V.02");
                    if (publicListing != null)
                        return Task.FromResult(new HttpResponseMessage(
                            HttpStatusCode.OK) { Content = new StringContent(publicListing) });
                    res = Json(new { ok = true, data = new {
                                        tracks = new[] { 1, 2 }
                                                     .Select(i => new { trackNumber = i, title = "Track " + i,
                                                                        durationSeconds = i + 1,
                                                                        url = "/mp3_2.0/2024/tool" + Date +
                                                                              ".v2/tool" + Date + ".v2.t0" +
                                                                              i + ".mp3" })
                                                     .ToArray()
                                    } });
                }
                else if (path == "/data/02-sources.js")
                    res = new HttpResponseMessage(
                        HttpStatusCode.OK) { Content = new StringContent(
                                                 "const SOURCES_DATA = {\"" + Show + "\":[{\"id\":" + Source +
                                                 (",\"driveUrl\":\"https://drive.google.com/drive/folders/" +
                                                  "testfolder123?usp=share\"}]};")) };
                else if (uri.Host == "tooldriveproject.net")
                {
                    if (publicSample != null)
                    {
                        res = new HttpResponseMessage(
                            HttpStatusCode.PartialContent) { Content = new ByteArrayContent(publicSample) };
                        res.Content.Headers.ContentRange =
                            new ContentRangeHeaderValue(0, publicSample.Length - 1, 3080074);
                    }
                    else if (breakTransfer && path.Contains("t02"))
                        res = new HttpResponseMessage(HttpStatusCode.InternalServerError);
                    else
                        res = new HttpResponseMessage(HttpStatusCode.OK) {
                            Content =
                                new ByteArrayContent(failAudio ? Encoding.ASCII.GetBytes("not audio") : audio)
                        };
                }
                else
                    throw new Exception("Unexpected request");
                return Task.FromResult(res);
            }
        }
        static async Task CheckStudioCovers(Func<string, object, Task> send, Fixture handler,
            ConcurrentDictionary<string, Dictionary<string, object>> output, ConcurrentDictionary<string, string> replies)
        {
            Func<string, string, Task> request = (edition, id) => send("plex", new { action = "studioCover", editionId = edition, requestId = id });
            Func<long> revision = () => Convert.ToInt64(output["macStudioState"]["coverRevision"]);
            const string prefix = "data:image/jpeg;base64,";

            Check(WindowsMediaService.StudioCoverPath("101", "/library/metadata/101/thumb/12") != null &&
                  WindowsMediaService.StudioCoverPath("101", "/library/metadata/101/thumb?token=secret") == null &&
                  WindowsMediaService.StudioCoverPath("101", "/library/metadata/101/thumb/%31") == null &&
                  WindowsMediaService.StudioCoverPath("101", "/library/metadata/101/thumb/../102") == null,
                  "Cover paths are exact edition metadata paths with an optional numeric revision");
            var oversizedDimensions = CoverImage(ImageFormat.Png);
            oversizedDimensions[18] = 0x20; oversizedDimensions[19] = 0;
            Check(WindowsMediaService.NormalizeStudioCover(oversizedDimensions) == "" &&
                  WindowsMediaService.NormalizeStudioCover(CoverImage(ImageFormat.Jpeg)).StartsWith(prefix, StringComparison.Ordinal),
                  "Decoder rejects oversized PNG dimensions and supports JPEG input");

            var editions = ((System.Collections.IList)output["macStudioState"]["editions"]).Cast<object>()
                .Select(x => (Dictionary<string, object>)x).ToArray();
            Check(editions.Where(a => (bool)a["hasCover"]).Select(a => (string)a["id"]).SequenceEqual(new[] { "101", "102", "107" }) &&
                  editions.All(a => !a.ContainsKey("thumb")), "Cover availability excludes foreign paths and never exposes thumbs");
            long initialRevision = revision();
            string playback = json.Serialize(output["windowsMediaReply"]);
            await send("plex", new { action = "studioCover", editionId = "101", requestId = "1", request = 9999 });
            string image = replies["1"];
            Check(image.StartsWith(prefix, StringComparison.Ordinal) && image.Length < 350000 &&
                  json.Serialize(output["windowsMediaReply"]) == playback,
                  "Studio cover returns only bounded JPEG data and leaves playback state alone");
            using (var jpg = new MemoryStream(Convert.FromBase64String(image.Substring(prefix.Length))))
            using (var decoded = Image.FromStream(jpg))
                Check(decoded.Width == 384 && decoded.Height == 192, "Studio cover keeps aspect ratio within 384 pixels");

            foreach (var id in new[] { "103", "104", "105", "106", "999" })
            {
                await request(id, id);
                Check(replies[id] == "", "No image fetch for unverified cover or edition " + id);
            }
            await request("101", "1234567890123");
            Check(handler.coverRequests == 1 && !replies.ContainsKey("1234567890123"), "Cover request IDs must be decimal strings of at most 12 characters");
            foreach (var mode in new[] { "redirect", "malformed", "oversize" })
            {
                handler.coverMode = mode;
                string id = (handler.coverRequests + 200).ToString();
                await request("102", id);
                Check(replies[id] == "", "Cover request safely handles " + mode);
            }
            handler.coverMode = null;

            var scan = new TaskCompletionSource<bool>(TaskCreationOptions.RunContinuationsAsynchronously);
            handler.scanGate = scan;
            var refresh = send("plex", new { action = "studioRefresh" });
            Check((bool)output["macStudioState"]["busy"], "Fixture holds the metadata scan in progress");
            await request("102", "3");
            Check(replies["3"].StartsWith(prefix, StringComparison.Ordinal), "Cover can load during an independent metadata scan");
            scan.SetResult(true);
            await refresh;
            handler.scanGate = null;
            Check(revision() > initialRevision, "Completing a scan advances its cover revision");

            int before = handler.coverRequests;
            handler.coverGate = new TaskCompletionSource<bool>(TaskCreationOptions.RunContinuationsAsynchronously);
            var first = request("101", "4");
            var second = request("102", "5");
            var third = request("107", "6");
            Check(handler.coverRequests == before + 2, "Only two cover fetches are active");
            initialRevision = revision();
            await send("plex", new { action = "studioLibrary", libraryId = "1" });
            await Task.WhenAll(first, second, third);
            handler.coverGate = null;
            Check(revision() > initialRevision && replies["4"] == "" && replies["5"] == "" && replies["6"] == "",
                  "Changing studio libraries cancels active and waiting covers and discards their images");
            await request("101", "7");
            Check(replies["7"] == "", "A previously loaded edition cannot fetch covers in another library");
            await send("plex", new { action = "studioLibrary", libraryId = "2" });
            await send("plex", new { action = "studioRefresh" });
        }

        static async Task CheckRecordingCoverage(string root, Func<string, object, Task> send,
            ConcurrentDictionary<string, Dictionary<string, object>> output)
        {
            string library = Path.Combine(root, "Recordings");
            Func<Dictionary<string, object>> coverage = () => (Dictionary<string, object>)output["macLibraryState"]["coverage"];
            Func<IEnumerable<Dictionary<string, object>>> items = () =>
                ((System.Collections.IList)output["macLibraryState"]["items"]).Cast<Dictionary<string, object>>();
            Func<Dictionary<long, string>> issues = () =>
                ((System.Collections.IList)coverage()["issues"]).Cast<Dictionary<string, object>>()
                    .ToDictionary(item => Convert.ToInt64(item["sourceId"]), item => (string)item["kind"]);
            Func<Task> scan = () => send("library", new { action = "coverage" });
            Func<string, long, long, string> manifest = (folder, sourceId, showId) => {
                string directory = Path.Combine(library, folder);
                Directory.CreateDirectory(directory);
                File.WriteAllText(Path.Combine(directory, "recording.json"), json.Serialize(new {
                    sourceId, showId, date = Date, venue = "Coverage fixture", version = "V.02",
                    tracks = new[] { new { file = "001.mp3", title = "Test recording" } }
                }));
                return Path.Combine(directory, "001.mp3");
            };

            string unaffiliated = manifest("-19", -19, 0);
            File.WriteAllBytes(unaffiliated, audio);
            string missing = manifest((Source + 1).ToString(), Source + 1, Show);
            string unsafeTrack = manifest((Source + 2).ToString(), Source + 2, Show);
            Directory.CreateDirectory(unsafeTrack);
            string locked = manifest((Source + 3).ToString(), Source + 3, Show);
            File.WriteAllBytes(locked, audio);
            string staged = manifest(".incoming-" + Guid.NewGuid().ToString("N"), Source + 4, Show);
            Directory.CreateDirectory(Path.Combine(library, "unrelated"));
            using (var held = new FileStream(locked, FileMode.Open, FileAccess.Read, FileShare.None)) await scan();
            var problems = issues();
            Check((string)coverage()["status"] == "complete" && problems.Count == 3 &&
                  problems[Source + 1] == "incomplete" && problems[Source + 2] == "inaccessible" &&
                  problems[Source + 3] == "inaccessible", "Recording scan distinguishes missing, unsafe and locked tracks");
            Check(items().Any(item => Convert.ToInt64(item["sourceId"]) == Source && Convert.ToInt64(item["showId"]) == Show) &&
                  items().Any(item => Convert.ToInt64(item["sourceId"]) == -19), "Recording scan retains completed and unlinked Library items");
            Check(!File.Exists(missing) && Directory.Exists(unsafeTrack) && File.Exists(locked) &&
                  File.Exists(Path.Combine(Path.GetDirectoryName(staged), "recording.json")), "Recording scan leaves all saved and in-progress entries untouched");
            Check(!json.Serialize(coverage()).Contains(library) && coverage().Count == 2 &&
                  ((System.Collections.IList)coverage()["issues"]).Cast<Dictionary<string, object>>().All(issue => issue.Count == 2),
                  "Coverage exposes only status and source issue IDs");

            string unknown = manifest("unattributed", Source + 8, Show);
            await scan();
            Check((string)coverage()["status"] == "partial" && items().Any(item => Convert.ToInt64(item["sourceId"]) == Source) &&
                  !issues().ContainsKey(Source + 8), "Unattributed manifests make the report partial and do not assert source identity");
            Check(!issues().ContainsKey(Source + 3), "A previously locked recording becomes available on rescan");
            File.Delete(Path.Combine(Path.GetDirectoryName(unknown), "recording.json"));

            string heldLibrary = Path.Combine(root, "coverage-held-recordings");
            Directory.Move(library, heldLibrary);
            try
            {
                await scan();
                Check((string)coverage()["status"] == "complete" && !items().Any() && !Directory.Exists(library),
                      "Coverage recognizes an absent library without creating it");
                File.WriteAllText(library, "Fixture file");
                await scan();
                Check((string)coverage()["status"] == "unavailable" && !items().Any() &&
                      (string)output["macLibraryState"]["error"] == "The recordings folder could not be opened." &&
                      File.ReadAllText(library) == "Fixture file", "An obstructed library root is unavailable and stays untouched");
                File.Delete(library);
                await send("library", new { action = "refresh" });
                Check(Directory.Exists(library), "Ordinary Library refresh retains its initial directory creation");
            }
            finally
            {
                if (Directory.Exists(library)) Directory.Delete(library);
                if (File.Exists(library)) File.Delete(library);
                Directory.Move(heldLibrary, library);
            }
        }

        static async Task CheckPlexCoverage(string root, Func<string, object, Task> send, Fixture handler,
                                            ConcurrentDictionary<string, Dictionary<string, object>> output)
        {
            const long requestBase = 1780000000000L;
            Func<long, Task> scan = id => send("plex", new { action = "coverage", requestId = requestBase + id,
                serverId = "fixture", libraryId = "1" });
            Func<Dictionary<string, object>> state = () => output["macPlexCoverageState"];
            Func<IEnumerable<int>> versions = () => ((System.Collections.IList)state()["matches"])
                .Cast<Dictionary<string, object>>().Select(item =>
                {
                    Check(item.Count == 2 && (string)item["date"] == Date, "Coverage emits only exact date and version evidence");
                    return Convert.ToInt32(item["version"]);
                });
            var prefsPath = Path.Combine(root, "plex-preferences.json");
            var tokenPath = Path.Combine(root, "plex-account.bin");
            var prefs = File.ReadAllBytes(prefsPath);
            var token = File.ReadAllBytes(tokenPath);
            var files = Directory.GetFiles(root).OrderBy(path => path).ToArray();

            await scan(1);
            Check((string)state()["status"] == "complete" && Convert.ToInt64(state()["requestId"]) == requestBase + 1 &&
                (string)state()["serverId"] == "fixture" && (string)state()["libraryId"] == "1" &&
                versions().SequenceEqual(new[] { 2, 3 }) && handler.coverageRequests == 2,
                "Coverage follows metadata pages and excludes wrong provenance, unsafe paths and duplicate track numbers");
            Check(handler.partRequests == 0 && prefs.SequenceEqual(File.ReadAllBytes(prefsPath)) &&
                token.SequenceEqual(File.ReadAllBytes(tokenPath)) &&
                files.SequenceEqual(Directory.GetFiles(root).OrderBy(path => path)),
                "Coverage requests no audio and writes no persistent state");

            foreach (var mode in new[] { "repeat", "truncate", "noTotal", "hidden" })
            {
                handler.coverageMode = mode;
                await scan(2);
                Check((string)state()["status"] == "partial" && versions().SequenceEqual(new[] { 2 }),
                    "Coverage keeps verified matches only for " + mode + " results");
            }
            handler.coverageMode = "foreign";
            await scan(3);
            Check((string)state()["status"] == "unavailable" && !versions().Any(),
                "Coverage rejects a response from the wrong section");
            handler.coverageMode = "empty";
            await scan(4);
            Check((string)state()["status"] == "complete" && !versions().Any(),
                "An explicit empty Plex inventory is complete");
            handler.coverageMode = null;
            handler.offline = true;
            await scan(5);
            handler.offline = false;
            Check((string)state()["status"] == "unavailable" && !versions().Any(),
                "Offline coverage never reuses stale matches");
            int requests = handler.coverageRequests;
            await send("plex", new { action = "coverage", requestId = requestBase + 6,
                serverId = "fixture", libraryId = "2" });
            Check((string)state()["status"] == "unavailable" && !versions().Any() &&
                handler.coverageRequests == requests, "Coverage cannot query a different music section");

            handler.coverageGate = new TaskCompletionSource<bool>();
            var pending = scan(7);
            await send("plex", new { action = "cancelCoverage", requestId = requestBase + 6 });
            Check(!pending.IsCompleted, "Cancellation for an old request leaves the current scan running");
            await send("plex", new { action = "cancelCoverage", requestId = requestBase + 7 });
            await pending;
            Check(Convert.ToInt64(state()["requestId"]) == requestBase + 6,
                "Canceled coverage never publishes a result");

            handler.coverageGate = new TaskCompletionSource<bool>();
            pending = scan(8);
            await send("plex", new { action = "selectLibrary", libraryId = "2" });
            await pending;
            handler.coverageGate = null;
            Check(Convert.ToInt64(state()["requestId"]) == requestBase + 8 && (string)state()["status"] == "idle" &&
                (string)state()["libraryId"] == "1" && !versions().Any(),
                "Changing the live library cancels its in-flight coverage and resets the old scope");
            await send("plex", new { action = "selectLibrary", libraryId = "1" });
        }

        static async Task CheckLiveAlbumPlex(WindowsMediaService service, Func<string, object, Task> send, Fixture handler,
                                             ConcurrentDictionary<string, Dictionary<string, object>> output)
        {
            const long requestId = 1790000000000L, nextSource = Source + 1;
            var preferred = new { showId = Show, sourceId = Source, date = Date, version = 2 };
            var fallback = new { showId = Show, sourceId = nextSource, date = Date, version = 3 };
            var tracks = new[]
            {
                new { title = "Parabola", aliases = new string[0], sources = new[] { preferred, fallback } },
                new { title = "Stinkfist", aliases = new string[0], sources = new[] { preferred } },
                new { title = "Ænema", aliases = new string[0], sources = new[] { preferred, fallback } },
                new { title = "Stinkfist", aliases = new string[0], sources = new[] { preferred } }
            };
            Func<Dictionary<string, object>> state = () => output["macLiveAlbumState"];
            Func<long, string, Task> scan = (id, library) => send("player", new { action = "liveAlbumPlexInventory",
                requestId = id, serverId = "fixture", libraryId = library });
            Func<long, long, Task> play = (id, request) => send("player", new { action = "liveAlbum",
                provider = "plex", requestId = id, request, serverId = "fixture", libraryId = "1", albumTitle = "Live album fixture", tracks });
            Func<long, Task> cancel = id => send("player", new { action = "cancelLiveAlbum", requestId = id });

            int inventoryRequests = handler.coverageRequests, mediaRequests = handler.partRequests;
            await play(requestId, 301);
            Check((string)state()["status"] == "unavailable" && handler.coverageRequests == inventoryRequests &&
                output["windowsMediaReply"].ContainsKey("error"), "Plex Live Album requires its matching native inventory");
            await scan(requestId + 1, "2");
            Check((string)state()["status"] == "unavailable" && handler.coverageRequests == inventoryRequests,
                "Plex Live Album refuses the independently configured studio library");

            handler.coverageMode = "liveAlbum";
            await scan(requestId + 2, "1");
            var matches = ((System.Collections.IList)state()["matches"]).Cast<Dictionary<string, object>>().ToArray();
            Check((string)state()["status"] == "inventory" && matches.Length == 2 &&
                matches.All(row => row.Count == 2 && (string)row["date"] == Date) &&
                matches.Select(row => Convert.ToInt32(row["version"])).SequenceEqual(new[] { 2, 3 }) &&
                handler.coverageRequests == inventoryRequests + 1 && handler.partRequests == mediaRequests,
                "Plex Live Album inventory sends only date and version from one scoped metadata scan");

            await play(requestId + 2, 302);
            var entries = ((System.Collections.IList)state()["entries"]).Cast<Dictionary<string, object>>().ToArray();
            var queue = output["windowsMediaReply"];
            var queued = ((System.Collections.IList)queue["tracks"]).Cast<Dictionary<string, object>>().ToArray();
            Check((string)state()["status"] == "ready" && (string)queue["origin"] == "plex" &&
                queued.Select(track => (string)track["title"]).SequenceEqual(new[] { "Parabola", "Stinkfist" }) &&
                entries.Select(entry => Convert.ToInt64(entry["sourceId"])).SequenceEqual(new[] { nextSource, Source }) &&
                handler.coverageRequests == inventoryRequests + 1 && handler.partRequests == mediaRequests,
                "Plex Live Album uses selected exact versions in album order, accepts non-archive copies, and avoids duplicate titles and refetches");
            Check(queued.All(track => ((string)track["url"]).StartsWith("https://media.tooldrive.invalid/", StringComparison.Ordinal)),
                "Plex Live Album queue uses opaque audio handles");
            var response = await service.OpenAsync(new Uri((string)queued[0]["url"]), "GET", "bytes=2-5");
            using (response.Content)
                Check(response.Status == 206 && handler.lastPartPath == "/library/parts/607/1/file.mp3",
                    "Plex Live Album streams the exact fallback recording through the authenticated audio proxy");
            response = await service.OpenAsync(new Uri((string)queued[1]["url"]), "GET", "bytes=2-5");
            using (response.Content)
                Check(response.Status == 206 && handler.lastPartPath == "/library/parts/603/1/file.mp3",
                    "Plex Live Album prefers the full archival file hierarchy within an exact date and version");

            await play(requestId + 2, 303);
            Check((string)state()["status"] == "unavailable", "Plex Live Album inventories belong to one playback request");
            handler.coverageGate = new TaskCompletionSource<bool>();
            var pending = scan(requestId + 3, "1");
            await cancel(requestId + 2);
            Check(!pending.IsCompleted, "An obsolete Plex Live Album cancel leaves the current scan running");
            await cancel(requestId + 3);
            await pending;
            Check((string)state()["status"] == "cancelled" && Convert.ToInt64(state()["requestId"]) == requestId + 3,
                "Canceling a Plex Live Album scan publishes no inventory");

            handler.coverageGate = null;
            await scan(requestId + 4, "1");
            await send("plex", new { action = "selectLibrary", libraryId = "2" });
            Check((string)state()["status"] == "cancelled" && Convert.ToInt64(state()["requestId"]) == requestId + 4,
                "Changing the selected live Plex library discards retained inventory");
            await send("plex", new { action = "selectLibrary", libraryId = "1" });
            await play(requestId + 4, 304);
            Check((string)state()["status"] == "unavailable", "Returning to an old Plex scope cannot revive stale inventory");

            handler.coverageGate = new TaskCompletionSource<bool>();
            pending = scan(requestId + 5, "1");
            await send("player", new { action = "playLibrary", itemId = Source, request = 305 });
            await pending;
            Check((string)state()["status"] == "cancelled" && Convert.ToInt64(output["windowsMediaReply"]["request"]) == 305,
                "Ordinary playback cancels a pending Plex Live Album scan");
            handler.coverageGate = null;
            handler.coverageMode = null;
        }

        static async Task Run(string root)
        {
            var output = new ConcurrentDictionary<string, Dictionary<string, object>>();
            var replies = new ConcurrentDictionary<string, string>();
            Action<string, object> emit = (name, data) =>
            {
                string raw;
                lock (json) raw = json.Serialize(data);
                Check(!raw.Contains("private-") && !raw.Contains("fixture.plex.direct"),
                      "UI receives only safe state: " + name);
                var fields = Body(data);
                if (name == "itoolStudioCoverState") replies[(string)fields["requestId"]] = (string)fields["image"];
                output[name] = fields;
            };
            var handler = new Fixture();
            var service = new WindowsMediaService(root, () => Catalog, emit, handler);
            Func<string, object, Task> send = (channel, p) => service.HandleAsync(channel, Body(p));
            await send("live",
                       new { action = "resolve", showId = Show, sources = new[] { new { id = Source } } });
            string folder = null;
            service.OpenOriginalFolder = (u, id) => folder = u.AbsoluteUri;
            await send("live", new { action = "openDownload", sourceId = Source });
            Check(folder == "https://drive.google.com/drive/folders/testfolder123",
                  "Validated original folder");
            await send("player", new { action = "load", sourceId = Source, showId = Show, request = 1 });
            var player = output["windowsMediaReply"];
            Func<Dictionary<string, object>, Uri> firstUrl = state => new Uri(
                (string)((Dictionary<string, object>)((System.Collections.IList)state["tracks"])[0])["url"]);
            var archiveURL = firstUrl(player);
            var direct = await service.OpenAsync(archiveURL, "GET", null);
            using (direct.Content)
            {
                Check(direct.Status == 200 && direct.Content.ReadByte() == 73,
                      "Archive playback streams audio");
            }
            string h = archiveURL.AbsolutePath.Substring(1);
            await send("player", new { action = "beginTrack", handle = h });
            var held = await service.OpenAsync(archiveURL, "GET", null);
            await send("player", new { action = "seekTrack", handle = h });
            var replacement = await service.OpenAsync(archiveURL, "GET", "bytes=0-");
            Check(held.Content.ReadByte() == -1, "Superseded range streams close on seek");
            await send("player", new { action = "release" });
            Check(replacement.Content.ReadByte() == -1, "Close releases network reader");
            handler.breakTransfer = true;
            await send("download", new { action = "save", showId = Show, sourceId = Source });
            Check((string)output["macDownloadState"]["status"] == "failed" &&
                      Directory.GetDirectories(Path.Combine(root, "Recordings")).Length == 0,
                  "Interrupted download fully rolls back");
            handler.breakTransfer = false;
            handler.failAudio = true;
            await send("download", new { action = "save", showId = Show, sourceId = Source });
            Check((string)output["macDownloadState"]["status"] == "failed", "Invalid audio rejected");
            handler.failAudio = false;
            await send("download", new { action = "save", showId = Show, sourceId = Source });
            Check((string)output["macDownloadState"]["status"] == "complete",
                  "Complete offline recording committed");
            await send("player",
                       new { action = "playLibrary", itemId = Source, request = 2, trackIndex = 1 });
            var offline = await service.OpenAsync(firstUrl(output["windowsMediaReply"]), "GET", "bytes=2-5");
            using (var m = new MemoryStream()) using (offline.Content)
            {
                offline.Content.CopyTo(m);
                Check(offline.Status == 206 && m.ToArray().SequenceEqual(audio.Skip(2).Take(4)),
                      "Offline seeking with correct bytes");
            }
            Check((await service.OpenAsync(archiveURL, "GET", null)).Status == 404, "Old handles revoked");
            var zip = Path.Combine(root, "original.zip");
            using (var z = ZipFile.Open(
                       zip, ZipArchiveMode.Create)) foreach (int n in new[] {
                                                                 10, 2, 1
                                                             }) using (var stream =
                                                                           z.CreateEntry("Original/Track " +
                                                                                         n + ".mp3")
                                                                               .Open())
                stream.Write(audio, 0, audio.Length);
            await service.ImportOriginalAsync(Source, zip);
            string manifest =
                File.ReadAllText(Path.Combine(root, "Recordings", Source.ToString(), "recording.json"));
            Check(manifest.IndexOf("Track 2", StringComparison.Ordinal) <
                      manifest.IndexOf("Track 10", StringComparison.Ordinal),
                  "ZIP import sorted and committed");
            string auth = null;
            service.OpenSignIn = s => auth = s;
            await send("plex", new { action = "connect" });
            Check(auth != null && auth.StartsWith("https://app.plex.tv/auth#?") && !auth.Contains("private-"),
                  "Plex secure browser sign-in");
            Check((string)output["macPlexState"]["status"] == "connected" &&
                      ((System.Collections.IList)output["macPlexState"]["libraries"]).Count == 2,
                  "Only music sections offered");
            await send("plex", new { action = "selectLibrary", libraryId = "1" });
            await send("plex", new { action = "search", query = "Paycom Center" });
            Check(((System.Collections.IList)output["macPlexState"]["matches"]).Count == 1,
                  "Venue search finds exact Plex archive");
            await send("plex", new { action = "play", sourceId = Source, showId = Show, request = 3 });
            var plexURL = firstUrl(output["windowsMediaReply"]);
            var media = await service.OpenAsync(plexURL, "GET", "bytes=2-5");
            using (media.Content)
            {
                Check(media.Status == 206 && handler.partRequests == 1,
                      "Authorized Plex direct playback and seeking");
            }
            Check(!Encoding.UTF8.GetString(File.ReadAllBytes(Path.Combine(root, "plex-account.bin")))
                       .Contains("private-account-test"),
                  "Credential file does not store plaintext");
            service.Dispose();
            handler = new Fixture();
            string activeCatalog = Catalog;
            service = new WindowsMediaService(root, () => activeCatalog, emit, handler);
            await send("plex", new { action = "status" });
            Check(handler.resources == 1 && (string)output["macPlexState"]["libraryId"] == "1",
                  "Relaunch restores server, library and account");
            await CheckPlexCoverage(root, send, handler, output);
            activeCatalog = json.Serialize(new { shows = new[]
            {
                new { id = Show, date = Date, venue = "Paycom Center", songs = new[] { "Parabola", "Stinkfist", "Aenema" },
                    sources = new[]
                    {
                        new { id = Source, status = "Confirmed", version = "V.02" },
                        new { id = Source + 1, status = "Unknown", version = "V.03" }
                    }
                }
            } });
            await CheckLiveAlbumPlex(service, send, handler, output);
            activeCatalog = Catalog;
            Check(WindowsMediaService.StudioCanonical("Salival (HDCD)") == "Salival" && WindowsMediaService.StudioCanonical("Opiate²") == "Opiate²" &&
                  WindowsMediaService.StudioCanonical("Opiate") == "Opiate" && WindowsMediaService.StudioCanonical("Undertow live") == null, "Canonical studio releases include Salival and distinguish Opiate²");
            await send("plex", new { action = "studioServers" });
            await send("plex", new { action = "studioLibrary", libraryId = "2" });
            Func<List<Dictionary<string, object>>> albums = () => ((System.Collections.IList)output["macStudioState"]["editions"]).Cast<object>().Select(x => (Dictionary<string, object>)x).ToList();
            Func<bool> scanComplete = () => (bool)output["macStudioState"]["scanComplete"];
            Check((bool)output["macStudioState"]["connected"] && !scanComplete(), "Selecting a studio library does not complete a scan");
            handler.repeatStudioPage = true;
            await send("plex", new { action = "studioRefresh" });
            Check(albums().Count == 0 && !scanComplete(), "First failed refresh does not complete a scan");
            handler.repeatStudioPage = false;
            await send("plex", new { action = "studioRefresh" });
            Check(albums().Count == 6 && albums().Any(a => (string)a["canonical"] == "Salival") && !albums().Any(a => (string)a["id"] == "106"), "Paginated TOOL albums include Salival and exclude other artists");
            Check(scanComplete(), "Successful scan marks the studio library scanned");
            await CheckStudioCovers(send, handler, output, replies);
            await send("plex", new { action = "studioLibrary", libraryId = "2" });
            await send("plex", new { action = "studioServer", serverId = "fixture" });
            Check(albums().Count == 6 && scanComplete(), "Reselecting the same studio library and server preserves its scan");
            await send("plex", new { action = "studioLibrary", libraryId = "1" });
            Check(albums().Count == 0 && !scanComplete(), "Changing library clears the previous scan");
            await send("plex", new { action = "studioRefresh" });
            Check(albums().Count == 0 && scanComplete(), "Successful scan can yield zero TOOL editions");
            await send("plex", new { action = "studioLibrary", libraryId = "2" });
            await send("plex", new { action = "studioRefresh" });
            Check((string)output["macPlexState"]["libraryId"] == "1", "Studio selection preserves live library");
            await send("plex", new { action = "studioMatch", editionId = "104", title = "Salival" });
            await send("plex", new { action = "studioPrefer", editionId = "102", title = "Ænima" });
            Check(albums().Count(a => (string)a["canonical"] == "Salival") == 2 && albums().Any(a => (string)a["id"] == "102" && (bool)a["preferred"]), "Manual matching and preferred edition selection");
            handler.repeatStudioPage = true;
            await send("plex", new { action = "studioRefresh" });
            Check(albums().Count == 6 && scanComplete() && ((string)output["macStudioState"]["message"]).Contains("repeated"), "Repeated page rejected without replacing the completed scan");
            handler.repeatStudioPage = false;
            var beforeBrowse = json.Serialize(output["windowsMediaReply"]);
            await send("plex", new { action = "studioTracks", editionId = "102" });
            var details = (Dictionary<string, object>)output["macStudioState"]["detail"];
            var detailedTracks = ((System.Collections.IList)details["tracks"]).Cast<object>().Select(x => (Dictionary<string, object>)x).ToList();
            Check(detailedTracks.Count == 2 && (string)detailedTracks[0]["id"] == "502" && Convert.ToInt32(detailedTracks[1]["disc"]) == 2,
                  "Track browsing preserves original IDs and disc positions");
            Check(json.Serialize(output["windowsMediaReply"]) == beforeBrowse, "Track browsing never starts playback");
            handler.missingStudioPosition = true;
            await send("plex", new { action = "studioTracks", editionId = "102" });
            var incompleteDetails = (Dictionary<string, object>)output["macStudioState"]["detail"];
            Check(((System.Collections.IList)incompleteDetails["tracks"]).Count == 2 && ((string)incompleteDetails["playbackIssue"]).Contains("track positions"),
                  "View tracks shows complete metadata even when Plex lacks an audio queue position");
            Check(json.Serialize(output["windowsMediaReply"]) == beforeBrowse, "Browsing incomplete track metadata never starts playback");
            handler.missingStudioPosition = false;
            await send("plex", new { action = "studioPlay", editionId = "102", trackIndex = 1, trackId = "501", request = 19 });
            Check(Convert.ToInt32(output["windowsMediaReply"]["startIndex"]) == 1, "Play from selected original track");
            await send("plex", new { action = "studioPlay", editionId = "102", trackIndex = 1, trackId = "stale", request = 18 });
            Check(output["windowsMediaReply"].ContainsKey("error"), "Reject stale track identity after metadata changes");
            await send("plex", new { action = "studioPlay", editionId = "102", request = 20 });
            var studioQueue = ((System.Collections.IList)output["windowsMediaReply"]["tracks"]).Cast<object>().Select(x => (Dictionary<string, object>)x).ToList();
            Check((string)studioQueue[0]["title"] == "Disc one" && (string)studioQueue[1]["title"] == "Disc two", "Studio playback orders discs and keeps media URLs opaque");
            var originalOrder = Enumerable.Range(0, 12).ToList();
            var randomOrder = WindowsMediaService.StudioShuffle(originalOrder, new Random(42));
            Check(randomOrder.OrderBy(x => x).SequenceEqual(originalOrder) && !randomOrder.SequenceEqual(originalOrder) && originalOrder[0] == 0, "Shuffle copies every item once without changing original order");
            Check(WindowsMediaService.StudioShuffle(new int[0], new Random(42)).Count == 0 && WindowsMediaService.StudioShuffle(new[] { 7 }, new Random(42))[0] == 7, "Empty and single-track shuffle");
            await send("plex", new { action = "studioPlay", editionId = "102", shuffle = true, request = 22 });
            var shuffledQueue = ((System.Collections.IList)output["windowsMediaReply"]["tracks"]).Cast<object>().Select(x => (Dictionary<string, object>)x).ToList();
            Check(shuffledQueue.Count == 2 && shuffledQueue.Select(x => (string)x["title"]).OrderBy(x => x).SequenceEqual(studioQueue.Select(x => (string)x["title"]).OrderBy(x => x)), "Shuffled edition keeps the complete track set");
            await send("plex", new { action = "studioPlay", editionId = "102", shuffle = true, trackIndex = 1, request = 23 });
            Check(output["windowsMediaReply"].ContainsKey("error"), "Shuffle rejects conflicting starting track");
            handler.badStudioTrack = true;
            await send("plex", new { action = "studioTracks", editionId = "102" });
            var inspectionError = (Dictionary<string, object>)output["macStudioState"]["detail"];
            Check((string)inspectionError["editionId"] == "102" && inspectionError.ContainsKey("error") && !inspectionError.ContainsKey("tracks"),
                  "A wrong-album track surfaces an inspection error for the requested edition");
            await send("plex", new { action = "studioPlay", editionId = "102", request = 21 });
            Check(output["windowsMediaReply"].ContainsKey("error"), "Wrong-album studio tracks rejected");
            service.Dispose(); handler = new Fixture(); service = new WindowsMediaService(root, () => Catalog, emit, handler);
            await send("plex", new { action = "studioServers" });
            Check((string)output["macStudioState"]["libraryId"] == "2", "Studio library remembered independently on relaunch");
            await send("plex", new { action = "studioRefresh" });
            Check(albums().Any(a => (string)a["id"] == "102" && (bool)a["preferred"]) && albums().Any(a => (string)a["id"] == "104" && (string)a["canonical"] == "Salival"), "Preferred edition and manual matching survive relaunch");
            await send("plex", new { action = "disconnect" });
            Check(!File.Exists(Path.Combine(root, "plex-account.bin")), "Disconnect clears credentials");
            Check(!(bool)output["macStudioState"]["connected"] && !scanComplete() && albums().Count == 0, "Disconnect clears studio online status and scan");
            var keptPreferences = File.ReadAllText(Path.Combine(root, "plex-preferences.json"));
            Check(keptPreferences.Contains("studio.library.") && keptPreferences.Contains("studio.preferred."), "Disconnect keeps nonsecret studio choices");
            handler.offline = true;
            await send("player", new { action = "playLibrary", itemId = Source, request = 4 });
            var saved = await service.OpenAsync(firstUrl(output["windowsMediaReply"]), "GET", null);
            using (saved.Content)
            {
                Check(saved.Status == 200, "Offline playback after relaunch");
            }
            await CheckRecordingCoverage(root, send, output);
            var recyclePolicy = new RecordingRecycleSink();
            Check(recyclePolicy.PreDeleteItem(0, IntPtr.Zero) != 0 &&
                      recyclePolicy.PreDeleteItem(0x80, IntPtr.Zero) == 0,
                  "Permanent deletion refused");
            service.RecycleRecording = (path, owner) =>
            { throw new IOException("Recycle Bin unavailable"); };
            await send("library", new { action = "remove", itemId = Source });
            Check(Directory.Exists(Path.Combine(root, "Recordings", Source.ToString())),
                  "Recycle Bin failure leaves recording available");
            service.RecycleRecording = (path, owner) =>
                Directory.Move(path, Path.Combine(root, "FixtureRecycleBin"));
            await send("library", new { action = "remove", itemId = Source });
            Check(Directory.Exists(Path.Combine(root, "FixtureRecycleBin")) &&
                      !Directory.Exists(Path.Combine(root, "Recordings", Source.ToString())),
                  "Remove moves whole recording to Recycle Bin");
            service.Dispose();
        }
        sealed class LiveAlbumFixture : HttpMessageHandler
        {
            internal const string AltDate = "2024-02-04";
            internal const long AltShow = Show + 1, AltSource = Source + 1;
            internal readonly List<string> Requests = new List<string>();
            internal TaskCompletionSource<bool> Gate;

            protected override async Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken token)
            {
                Uri uri = request.RequestUri;
                if (uri.Host != "tooldriveproject.net" || uri.Scheme != "https")
                    throw new Exception("Live Albums use the trusted archive only");
                if (uri.AbsolutePath.StartsWith("/mp3_2.0/2024/tool", StringComparison.Ordinal))
                    return new HttpResponseMessage(HttpStatusCode.OK) { Content = new ByteArrayContent(audio) };
                if (uri.AbsolutePath != "/api/stream/resolve.php")
                    throw new Exception("Live Albums use the archive resolver only");
                Requests.Add(uri.Query);
                bool first = uri.Query == "?date=" + Date + "&ver=2";
                if (!first && uri.Query != "?date=" + AltDate + "&ver=1")
                    throw new Exception("Live Albums resolve only canonical catalog dates and versions");
                var gate = Gate;
                if (first && gate != null)
                    using (token.Register(() => gate.TrySetCanceled())) await gate.Task;
                token.ThrowIfCancellationRequested();
                string stem = first ? "tool" + Date + ".v2" : "tool" + AltDate + ".v1";
                var titles = first ? new[] { "Parabol", "  STÍNKFIST  ", "Ænema", "Aenema" }
                                   : new[] { "Pàrabola", "Ænema", "Forty Six and 2", "LAMC" };
                var response = new { ok = true, data = new { tracks = titles.Select((title, i) => new
                {
                    trackNumber = i + 1, title, durationSeconds = 48 + i,
                    url = "/mp3_2.0/2024/" + stem + "/" + stem + ".t0" + (i + 1) + ".mp3"
                }).ToArray() } };
                return new HttpResponseMessage(HttpStatusCode.OK) { Content = new StringContent(json.Serialize(response)) };
            }
        }

        static async Task CheckLiveAlbums(string root)
        {
            const long publicRequest = 1760000000000L;
            const long otherShow = LiveAlbumFixture.AltShow, otherSource = LiveAlbumFixture.AltSource;
            const string otherDate = LiveAlbumFixture.AltDate;
            string catalog = json.Serialize(new { shows = new[]
            {
                new { id = Show, date = Date, venue = "Preferred", songs = new[] { "Stinkfist", "Parabola", "Ænema" },
                    setlist = new[] { new { title = "Other" } },
                    sources = new[] { new { id = Source, status = "OTD", version = "V.02" } } },
                new { id = otherShow, date = otherDate, venue = "Fallback", songs = new[] { "Parabola", "L.A.M.C." },
                    setlist = new[] { new { title = "Ænema" }, new { title = "Forty Six and 2" } },
                    sources = new[] { new { id = otherSource, status = "OTD", version = "V.01" } } }
            } });
            var output = new ConcurrentDictionary<string, Dictionary<string, object>>();
            var handler = new LiveAlbumFixture();
            var phases = new List<string>();
            using (var service = new WindowsMediaService(root, () => catalog, (name, state) =>
                {
                    var body = Body(state);
                    if (name == "macLiveAlbumState") phases.Add((string)body["status"]);
                    output[name] = body;
                }, handler))
            {
                var first = new { showId = Show, sourceId = Source, date = Date, version = 2 };
                var fallback = new { showId = otherShow, sourceId = otherSource, date = otherDate, version = 1 };
                var incorrectDate = new { showId = Show, sourceId = Source, date = otherDate, version = 2 };
                var incorrectVersion = new { showId = Show, sourceId = Source, date = Date, version = 4 };
                var slots = new[]
                {
                    new { title = "Parabola", aliases = new string[0], sources = new[] { first, fallback } },
                    new { title = "Stinkfist", aliases = new string[0], sources = new[] { incorrectDate, incorrectVersion, first } },
                    new { title = "Ænema", aliases = new string[0], sources = new[] { first, fallback } },
                    new { title = "Forty Six & 2", aliases = new[] { "Forty Six and 2" }, sources = new[] { fallback } },
                    new { title = "Parabol", aliases = new string[0], sources = new[] { first } },
                    new { title = "Parabola", aliases = new string[0], sources = new[] { fallback } },
                    new { title = "L.A.M.C.", aliases = new string[0], sources = new[] { fallback } }
                };
                Func<long, long, object, Task> album = (request, id, tracks) => service.HandleAsync("player",
                    Body(new { action = "liveAlbum", albumTitle = "Live album fixture", request, requestId = id, tracks }));
                Func<long, Task> cancel = id => service.HandleAsync("player", Body(new { action = "cancelLiveAlbum", requestId = id }));
                Func<string, Dictionary<string, object>[]> rows = callback =>
                    ((System.Collections.IList)output[callback][callback == "macLiveAlbumState" ? "entries" : "tracks"])
                    .Cast<Dictionary<string, object>>().ToArray();

                await album(101, publicRequest, slots);
                var entries = rows("macLiveAlbumState");
                var queued = rows("windowsMediaReply");
                var terminal = output["macLiveAlbumState"];
                Check((string)terminal["status"] == "ready" && Convert.ToInt32(terminal["completed"]) == slots.Length &&
                    Convert.ToInt32(terminal["total"]) == slots.Length && phases.First() == "preparing",
                    "Live album reports preparation and its completed partial result");
                Check(queued.Select(t => t["title"]).SequenceEqual(new[] { "Parabola", "Stinkfist", "Ænema", "Forty Six & 2" }) &&
                      entries.Select(e => Convert.ToInt32(e["index"])).SequenceEqual(Enumerable.Range(0, 4)) &&
                      entries.Select(e => Convert.ToInt64(e["sourceId"])).SequenceEqual(new[] { otherSource, Source, otherSource, otherSource }),
                      "Live album keeps album order, follows explicit aliases, falls back from ambiguity, and skips unavailable or reused tracks");
                Check(handler.Requests.SequenceEqual(new[] { "?date=" + Date + "&ver=2", "?date=" + otherDate + "&ver=1" }),
                      "Live album validates source references and fetches each manifest once");
                Check(queued.All(t => ((string)t["url"]).StartsWith("https://media.tooldrive.invalid/", StringComparison.Ordinal)) &&
                      entries.All(e => e.Count == 3), "Live album exposes opaque audio handles and catalog identities");
                var audioReply = await service.OpenAsync(new Uri((string)queued[0]["url"]), "GET", null);
                using (audioReply.Content)
                    Check(audioReply.Status == 200 && audioReply.Content.ReadByte() == 73,
                          "Live album uses the existing archive audio proxy");

                int fetched = handler.Requests.Count;
                await album(102, publicRequest + 1, Enumerable.Repeat(slots[0], 26).ToArray());
                Check((string)output["macLiveAlbumState"]["status"] == "unavailable" &&
                      output["windowsMediaReply"].ContainsKey("error") && handler.Requests.Count == fetched,
                      "Oversized live album plans are refused before network access");

                handler.Gate = new TaskCompletionSource<bool>();
                var pending = album(103, publicRequest + 2, new[] { slots[1] });
                await cancel(publicRequest + 1);
                Check(!pending.IsCompleted, "An obsolete cancel cannot stop the active album");
                await cancel(publicRequest + 2);
                await pending;
                Check((string)output["macLiveAlbumState"]["status"] == "cancelled" &&
                      Convert.ToInt64(output["windowsMediaReply"]["request"]) == 102,
                      "Canceling the active album publishes no queue");

                handler.Gate = new TaskCompletionSource<bool>();
                pending = album(104, publicRequest + 3, new[] { slots[1] });
                await service.HandleAsync("player", Body(new { action = "load", showId = otherShow,
                                                               sourceId = otherSource, request = 105 }));
                await pending;
                Check((string)output["macLiveAlbumState"]["status"] == "cancelled" &&
                      Convert.ToInt64(output["macLiveAlbumState"]["requestId"]) == publicRequest + 3 &&
                      Convert.ToInt64(output["windowsMediaReply"]["request"]) == 105,
                      "A later playback request cancels live album preparation without replacing its queue");
            }
        }

        static async Task Replay(string root, string list, string sample)
        {
            var handler = new Fixture { publicListing = File.ReadAllText(list),
                                        publicSample = File.ReadAllBytes(sample) };
            Dictionary<string, object> queue = null;
            using (var service = new WindowsMediaService(root, () => Catalog,
                                                         (name, data) =>
                                                         {
                                                             if (name == "windowsMediaReply")
                                                                 queue = Body(data);
                                                         },
                                                         handler))
            {
                await service.HandleAsync(
                    "player", Body(new { action = "load", showId = Show, sourceId = Source, request = 1 }));
                var tracks = (System.Collections.IList)queue["tracks"];
                Check(tracks.Count == 17, "Current public archive resolves all 17 tracks");
                var t = (Dictionary<string, object>)tracks[0];
                Check((string)t["title"] == "intro", "Current public titles kept");
                var response = await service.OpenAsync(new Uri((string)t["url"]), "GET", "bytes=0-65535");
                using (var saved = new MemoryStream()) using (response.Content)
                {
                    response.Content.CopyTo(saved);
                    Check(response.Status == 206 && saved.Length == 65536 &&
                              saved.ToArray().SequenceEqual(handler.publicSample),
                          "Current archive MP3 ranged bytes pass through exactly");
                }
            }
        }
        static void CheckPosters(string root)
        {
            string originals = Path.Combine(root, "input", "2020");
            Directory.CreateDirectory(originals);
            string png = Path.Combine(originals, "2020-01-22 Dallas.png");
            byte[] original = CoverImage(ImageFormat.Png);
            File.WriteAllBytes(png, original);
            File.WriteAllText(Path.Combine(originals, "notes.txt"), "Dallas");
            var batch = ConcertPosterController.FindFiles(new[] { Path.Combine(root, "input") }, true);
            Check(batch.files.Count == 1 && batch.files.Single().Value == png && batch.files.Single().Key.Length == 32,
                  "Poster folder scan finds nested images and gives each a temporary token");
            var store = new ConcertPosterStore(root);
            store.Assign(Show, png, Source);
            var reopened = new ConcertPosterStore(root);
            var poster = reopened.List().Single();
            Check(poster.showId == Show && poster.sourceId == Source && poster.filename == Path.GetFileName(png)
                  && poster.jpeg == null && reopened.Read(Show, true).jpeg[0] == 0xff, "Poster and source survive reopening; listing reads metadata only");
            string invalid = Path.Combine(originals, "broken.jpg");
            File.WriteAllText(invalid, "invalid image");
            bool rejected = false;
            try { reopened.Assign(Show, invalid, null); }
            catch (InvalidDataException) { rejected = true; }
            Check(rejected && reopened.Read(Show, false).sourceId == Source, "Failed replacement keeps existing poster and source");
            reopened.Assign(Show, png, null);
            Check(reopened.Read(Show, false).sourceId == Source, "Replacing artwork preserves preferred recording");
            reopened.Prefer(Show, null);
            Check(reopened.Read(Show, false).sourceId == null, "Preferred recording can be cleared");
            reopened.Remove(Show);
            Check(reopened.List().Length == 0 && File.ReadAllBytes(png).SequenceEqual(original),
                  "Removing a wall poster preserves the original image");
        }

        static int Main(string[] args)
        {
            string root =
                Path.Combine(Path.GetTempPath(), "ToolDriveMediaChecks-" + Guid.NewGuid().ToString("N"));
            try
            {
                CheckPosters(Path.Combine(root, "PosterFixture"));
                if (args.Length == 1 && args[0] == "--posters") return 0;
                Run(root).GetAwaiter().GetResult();
                CheckLiveAlbums(Path.Combine(root, "LiveAlbumFixture")).GetAwaiter().GetResult();
                if (args.Length == 2)
                    Replay(root, args[0], args[1]).GetAwaiter().GetResult();
                return 0;
            }
            catch (Exception e)
            {
                Console.Error.WriteLine(e);
                return 1;
            }
            finally
            {
                if (Directory.Exists(root))
                    Directory.Delete(root, true);
            }
        }
    }
}
