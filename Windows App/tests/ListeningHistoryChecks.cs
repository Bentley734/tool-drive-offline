using System;
using System.Collections;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Web.Script.Serialization;
using ToolDriveOffline;

internal static class ListeningHistoryChecks
{
    private static readonly JavaScriptSerializer Json = new JavaScriptSerializer();
    private const long TestDate = 1760000000000L;

    private static void Check(bool result, string description)
    {
        if (!result) throw new Exception(description);
    }

    private static Dictionary<string, object> Map(object data)
    {
        return (Dictionary<string, object>)Json.DeserializeObject(Json.Serialize(data));
    }

    private static Dictionary<string, object> Entry(string id, int seconds, string title = "The Grudge", long date = TestDate)
    {
        return new Dictionary<string, object>
        {
            { "id", id }, { "kind", "studio" }, { "title", title }, { "context", "Lateralus" },
            { "playedAt", date }, { "seconds", seconds }
        };
    }

    private static string Epoch(ListeningHistory store) { return (string)Map(store.State())["epoch"]; }

    private static IList Entries(ListeningHistory store) { return (IList)Map(store.State())["entries"]; }

    private static void Run(string directory)
    {
        var file = Path.Combine(directory, "listening-history.json");
        var store = new ListeningHistory(directory);
        string absent = Epoch(store);
        Check(!(bool)Map(store.State())["enabled"] && !File.Exists(file), "An unused profile is opt-in with no history file");
        Check(!store.Record(absent, Entry("first", 30)) && !File.Exists(file), "Recording before opt-in writes nothing");
        store.SetEnabled(true);
        string consent = Epoch(store);
        Check(consent != absent && !store.Record(absent, Entry("stale", 30)), "Opt-in rotates the epoch");
        Check(!store.Record(consent, Entry("bad-seconds", 86401)) && !store.Record(consent, Entry("too-long", 30, new string('x', 201))), "Entry bounds are validated");
        foreach (string text in new[] { "http://host.example", "/Users/private/music.flac", "X-Plex-Token=private", "Bearer private", "password=private", "C:\\music\\track.wav" })
            Check(!store.Record(consent, Entry("private", 30, text)), "Private playback details are rejected");

        var first = Entry("first", 30);
        first["url"] = "https://host.example/?X-Plex-Token=private";
        first["path"] = "/Users/private/music.flac";
        Check(store.Record(consent, first), "A qualified entry is written");
        Check(!store.Record(consent, Entry("first", 25)), "Old samples do not lower the recorded duration");
        Check(store.Record(consent, Entry("first", 65, "Changed title", TestDate + 300)), "A later sample updates the entry");
        store = new ListeningHistory(directory);
        var row = (Dictionary<string, object>)Entries(store)[0];
        Check(Epoch(store) == consent && Entries(store).Count == 1 && (int)row["seconds"] == 65 && row.Count == 6 &&
              (string)row["title"] == "The Grudge" && (long)row["playedAt"] == TestDate, "Only the approved fields and original identity survive restart");

        string export = Path.Combine(directory, "export.json");
        store.Export(export);
        string exported = File.ReadAllText(export);
        Check(exported.Contains("The Grudge") && !exported.Contains("private") && !exported.Contains(consent) &&
              !exported.Contains("enabled"), "Export contains history entries without consent or credentials");
        try { store.Export(file); throw new Exception("Export cannot overwrite the live store"); }
        catch (IOException) { }

        store.SetEnabled(false);
        Check(Epoch(store) != consent && Entries(store).Count == 1 && !store.Record(consent, Entry("stale", 30)), "Opt-out retains entries and drops stale activity");
        store.SetEnabled(true);
        string reenabled = Epoch(store);
        var staleStore = new ListeningHistory(directory);
        store.Clear();
        Check((bool)Map(store.State())["enabled"] && Entries(store).Count == 0 && Epoch(store) != reenabled &&
              !store.Record(reenabled, Entry("stale", 30)), "Clear keeps consent and invalidates pending activity");
        Check(!staleStore.Record(reenabled, Entry("stale", 30)), "A stale instance cannot bring back cleared history");

        var overflow = Enumerable.Range(1, ListeningHistory.MaximumEntries).Select(i => Entry("row" + i, 30, date: TestDate + i)).ToArray();
        File.WriteAllText(file, Json.Serialize(new { version = 1, enabled = true, epoch = consent, entries = overflow }));
        store = new ListeningHistory(directory);
        Check(Entries(store).Count == ListeningHistory.MaximumEntries && !store.Record(consent, Entry("older", 30)), "Only the newest entries are retained");
        Check(store.Record(consent, Entry("newer", 30, date: TestDate + overflow.Length + 1)) && Entries(store).Count == ListeningHistory.MaximumEntries &&
              (string)((Dictionary<string, object>)Entries(store)[0])["id"] == "newer", "New entries displace older history at the limit");

        File.WriteAllText(file, "{\"version\":2}");
        store = new ListeningHistory(directory);
        Check((bool)Map(store.State())["error"] && !(bool)Map(store.State())["enabled"], "Unsupported local history fails safe");
        try { store.SetEnabled(true); throw new Exception("Opt-in cannot overwrite unreadable history"); }
        catch (IOException) { }
        Check(File.ReadAllText(file) == "{\"version\":2}", "Unreadable local history stays on disk until clear");
        store.Clear();
        Check(!(bool)Map(new ListeningHistory(directory).State())["error"], "Explicit clear recovers the store");
        Check(Directory.GetFiles(directory, ".itool-history-*.tmp").Length == 0, "Atomic writes leave no temporary files");
    }

    public static int Main()
    {
        string directory = Path.Combine(Path.GetTempPath(), "iTool.ListeningHistoryTests." + Guid.NewGuid().ToString("N"));
        try
        {
            Run(directory);
            Console.WriteLine("Windows listening history checks passed.");
            return 0;
        }
        finally { if (Directory.Exists(directory)) Directory.Delete(directory, true); }
    }
}
