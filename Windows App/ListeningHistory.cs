using System;
using System.Collections;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using System.Web.Script.Serialization;

namespace ToolDriveOffline
{
    internal sealed class ListeningHistory
    {
        internal const int MaximumEntries = 2000;
        private const int MaximumFileBytes = 8 * 1024 * 1024;
        private const long MaximumTimestamp = 253402300799999L;
        private static readonly UTF8Encoding Utf8 = new UTF8Encoding(false, true);
        private static readonly Regex Identifier = new Regex(@"\A[A-Za-z0-9_-]{1,100}\z", RegexOptions.CultureInvariant);
        private static readonly Regex PrivateMetadata = new Regex(
            @"://|\b(?:file:|www\.|x[-_ ]plex[-_ ]token\b|bearer\s+\S|(?:\w*token|api[-_ ]?key|authorization|password)\s*[:=])|\\|(?:^|[\s(])(?:~|\.{1,2})?/\S|\b[^\s/]+/[^\s/]+\.(?:flac|wav|m4a|mp3|aif|aiff|ogg|opus|shn|zip)\b",
            RegexOptions.IgnoreCase | RegexOptions.CultureInvariant);

        private readonly string path;
        private bool enabled;
        private string epoch = NewEpoch();
        private Entry[] entries = new Entry[0];
        private bool unreadable;

        internal ListeningHistory(string profile)
        {
            path = Path.GetFullPath(Path.Combine(profile, "listening-history.json"));
            Refresh();
        }

        internal void Refresh()
        {
            try { Load(); unreadable = false; }
            catch (InvalidDataException) { ResetUnreadable(); }
            catch (IOException) { ResetUnreadable(); }
            catch (UnauthorizedAccessException) { ResetUnreadable(); }
            catch (ArgumentException) { ResetUnreadable(); }
            catch (InvalidOperationException) { ResetUnreadable(); }
        }

        private void ResetUnreadable()
        {
            enabled = false;
            entries = new Entry[0];
            unreadable = true;
        }

        internal object State(string message = null, bool error = false)
        {
            if (unreadable && message == null)
            {
                message = "Listening history could not be read. Clear it to start again.";
                error = true;
            }
            return new { enabled, epoch, entries, message, error };
        }

        internal void SetEnabled(bool value)
        {
            using (LockStore())
            {
                Refresh();
                if (unreadable) throw new IOException("Clear unreadable listening history first.");
                if (value != enabled) Save(value, NewEpoch(), entries);
            }
        }

        internal void Clear()
        {
            using (LockStore())
            {
                Refresh();
                Save(enabled, NewEpoch(), new Entry[0]);
                unreadable = false;
            }
        }

        internal bool Record(string expectedEpoch, Dictionary<string, object> data)
        {
            if (!enabled || !String.Equals(epoch, expectedEpoch, StringComparison.Ordinal)) return false;
            Entry entry = ParseEntry(data);
            if (entry == null) return false;
            using (LockStore())
            {
                Refresh();
                if (unreadable) throw new IOException("Clear unreadable listening history first.");
                if (!enabled || !String.Equals(epoch, expectedEpoch, StringComparison.Ordinal)) return false;
                return SaveEntry(entry);
            }
        }

        private bool SaveEntry(Entry entry)
        {
            int index = Array.FindIndex(entries, existing => existing.id == entry.id);
            Entry[] next;
            if (index >= 0)
            {
                Entry original = entries[index];
                if (entry.kind != original.kind || entry.seconds <= original.seconds) return false;
                next = (Entry[])entries.Clone();
                next[index] = new Entry(original.id, original.kind, original.title, original.context, original.playedAt, entry.seconds);
            }
            else
            {
                next = Recent(entries.Concat(new[] { entry }));
                if (!next.Contains(entry)) return false;
            }
            Save(enabled, epoch, next);
            return true;
        }

        internal void Export(string destination)
        {
            Refresh();
            if (unreadable || String.Equals(path, Path.GetFullPath(destination), StringComparison.OrdinalIgnoreCase))
                throw new IOException("Choose another destination for the history export.");
            WriteAtomically(destination, Serializer().Serialize(new { version = 1, entries }));
        }

        private void Load()
        {
            FileAttributes attributes;
            try { attributes = File.GetAttributes(path); }
            catch (FileNotFoundException) { enabled = false; entries = new Entry[0]; return; }
            catch (DirectoryNotFoundException) { enabled = false; entries = new Entry[0]; return; }
            if ((attributes & (FileAttributes.Directory | FileAttributes.ReparsePoint)) != 0) throw new InvalidDataException();
            Dictionary<string, object> data;
            using (var stream = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.Read | FileShare.Delete))
            using (var reader = new StreamReader(stream, Utf8, false))
            {
                if (stream.Length > MaximumFileBytes) throw new InvalidDataException();
                data = Serializer().DeserializeObject(reader.ReadToEnd()) as Dictionary<string, object>;
            }
            long version;
            var storedEpoch = Field(data, "epoch") as string;
            var storedConsent = Field(data, "enabled");
            var storedEntries = Field(data, "entries") as IList;
            Guid epochId;
            if (!Integer(Field(data, "version"), out version) || version != 1 ||
                !Guid.TryParseExact(storedEpoch, "D", out epochId) || !(storedConsent is bool) ||
                storedEntries == null || storedEntries.Count > MaximumEntries)
                throw new InvalidDataException();
            var unique = new Dictionary<string, Entry>(StringComparer.Ordinal);
            foreach (object item in storedEntries)
            {
                Entry entry = ParseEntry(item as Dictionary<string, object>);
                if (entry == null || unique.ContainsKey(entry.id)) throw new InvalidDataException();
                unique.Add(entry.id, entry);
            }
            enabled = (bool)storedConsent;
            epoch = storedEpoch;
            entries = Recent(unique.Values);
        }

        private FileStream LockStore()
        {
            string directory = Path.GetDirectoryName(path);
            Directory.CreateDirectory(directory);
            string lockPath = Path.Combine(directory, ".listening-history.lock");
            // Separate sessions can share this profile even though each session runs one iTool instance.
            for (int attempt = 0; ; attempt++)
            {
                try { return new FileStream(lockPath, FileMode.OpenOrCreate, FileAccess.ReadWrite, FileShare.None); }
                catch (IOException error)
                {
                    int code = error.HResult & 0xffff;
                    if (attempt >= 10 || (code != 32 && code != 33)) throw;
                    Thread.Sleep(20);
                }
            }
        }

        private void Save(bool nextEnabled, string nextEpoch, Entry[] nextEntries)
        {
            WriteAtomically(path, Serializer().Serialize(new { version = 1, enabled = nextEnabled, epoch = nextEpoch, entries = nextEntries }));
            enabled = nextEnabled;
            epoch = nextEpoch;
            entries = nextEntries;
        }

        private static void WriteAtomically(string destination, string json)
        {
            var bytes = Utf8.GetBytes(json);
            if (bytes.Length > MaximumFileBytes) throw new InvalidDataException();
            string fullPath = Path.GetFullPath(destination);
            string directory = Path.GetDirectoryName(fullPath);
            Directory.CreateDirectory(directory);
            string temp = Path.Combine(directory, ".itool-history-" + NewEpoch() + ".tmp");
            try
            {
                using (var stream = new FileStream(temp, FileMode.CreateNew, FileAccess.Write, FileShare.None))
                {
                    stream.Write(bytes, 0, bytes.Length);
                    stream.Flush(true);
                }
                if (File.Exists(fullPath)) File.Replace(temp, fullPath, null);
                else File.Move(temp, fullPath);
            }
            finally
            {
                try { File.Delete(temp); }
                catch (IOException) { }
                catch (UnauthorizedAccessException) { }
            }
        }

        private static Entry ParseEntry(Dictionary<string, object> data)
        {
            var id = Field(data, "id") as string;
            var kind = Field(data, "kind") as string;
            string title = SafeText(Field(data, "title") as string, 200);
            string context = SafeText(Field(data, "context") as string, 240);
            long playedAt, seconds;
            if (!ValidId(id) || (kind != "live" && kind != "studio") || String.IsNullOrEmpty(title) || context == null ||
                !Integer(Field(data, "playedAt"), out playedAt) || playedAt < 1 || playedAt > MaximumTimestamp ||
                !Integer(Field(data, "seconds"), out seconds) || seconds < 1 || seconds > 86400) return null;
            return new Entry(id, kind, title, context, playedAt, (int)seconds);
        }

        private static string SafeText(string text, int limit)
        {
            if (text == null || text.Length > limit || text.Any(Char.IsControl) || PrivateMetadata.IsMatch(text)) return null;
            try { Utf8.GetByteCount(text); }
            catch (EncoderFallbackException) { return null; }
            return text.Trim();
        }

        private static bool Integer(object value, out long number)
        {
            if (value is int) { number = (int)value; return true; }
            if (value is long) { number = (long)value; return true; }
            number = 0;
            return false;
        }

        internal static object Field(Dictionary<string, object> data, string name)
        {
            object value;
            return data != null && data.TryGetValue(name, out value) ? value : null;
        }

        private static bool ValidId(string id) { return id != null && Identifier.IsMatch(id); }
        private static string NewEpoch() { return Guid.NewGuid().ToString("D"); }
        private static JavaScriptSerializer Serializer() { return new JavaScriptSerializer { MaxJsonLength = MaximumFileBytes, RecursionLimit = 16 }; }
        private static Entry[] Recent(IEnumerable<Entry> list)
        {
            return list.OrderByDescending(item => item.playedAt).ThenByDescending(item => item.id, StringComparer.Ordinal).Take(MaximumEntries).ToArray();
        }

        private sealed class Entry
        {
            public string id { get; private set; }
            public string kind { get; private set; }
            public string title { get; private set; }
            public string context { get; private set; }
            public long playedAt { get; private set; }
            public int seconds { get; private set; }

            internal Entry(string id, string kind, string title, string context, long playedAt, int seconds)
            {
                this.id = id;
                this.kind = kind;
                this.title = title;
                this.context = context;
                this.playedAt = playedAt;
                this.seconds = seconds;
            }
        }
    }
}
