using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Threading;
using System.Threading.Tasks;
using System.Windows.Forms;

namespace ToolDriveOffline
{
    internal sealed class ConcertPosterController
    {
        const int MaxFiles = 2000, MaxEntries = 100000;
        readonly Form owner;
        readonly ConcertPosterStore store;
        readonly Func<long, long, bool> validSource;
        readonly Action<object> emit;
        readonly SemaphoreSlim worker = new SemaphoreSlim(1);
        Dictionary<string, string> selected = new Dictionary<string, string>();
        int generation;
        bool picking;

        internal ConcertPosterController(Form owner, string profile, Func<long, long, bool> validSource, Action<object> emit)
        {
            this.owner = owner;
            store = new ConcertPosterStore(profile);
            this.validSource = validSource;
            this.emit = emit;
        }

        static object Field(Dictionary<string, object> request, string key)
        {
            object value;
            return request.TryGetValue(key, out value) ? value : null;
        }

        static long Id(object value)
        {
            long result;
            return Int64.TryParse(Convert.ToString(value, CultureInfo.InvariantCulture), NumberStyles.None,
                CultureInfo.InvariantCulture, out result) ? result : -1;
        }

        internal async Task Handle(Dictionary<string, object> request)
        {
            if (request == null) return;
            string action = Field(request, "action") as string;
            object requestId = Field(request, "requestId");
            if (requestId != null && !(requestId is int) && !(requestId is long) &&
                !(requestId is string && ((string)requestId).Length <= 128)) return;
            try
            {
                if (action == "pick")
                {
                    if (picking) return;
                    picking = true;
                    int scope = ++generation;
                    selected.Clear();
                    bool folder = Object.Equals(Field(request, "folder"), true);
                    // WebView2's message handler must return before a modal dialog opens.
                    owner.BeginInvoke(new Action(() => Pick(folder, scope)));
                    return;
                }
                if (action == "finish") { ++generation; selected.Clear(); return; }
                string token = Field(request, "token") as string, path = null;
                if ((action == "preview" || action == "assign") &&
                    (token == null || !selected.TryGetValue(token, out path)))
                    throw new InvalidDataException("Select the poster again to import it.");
                long showId = Id(Field(request, "showId"));
                object source = Field(request, "sourceId");
                long sourceId = source == null ? 0 : Id(source);
                if ((action == "assign" || action == "prefer") && (sourceId < 0 || !validSource(showId, sourceId)))
                    throw new InvalidDataException("Choose a current show and recording from the archive.");
                await worker.WaitAsync();
                try
                {
                    object result = await Task.Run<object>(() => {
                        switch (action)
                        {
                            case "list": return new { @event = "list", items = store.List(), requestId };
                            case "preview": return new { @event = "image", token, requestId, dataURL = ImageUrl(ConcertPosterStore.Thumbnail(path)) };
                            case "image": return new { @event = "image", showId, requestId, dataURL = ImageUrl(store.Read(showId, true).jpeg) };
                            case "assign":
                            case "prefer":
                                long? preference = sourceId > 0 ? sourceId : (long?)null;
                                var poster = action == "assign" ? store.Assign(showId, path, preference) : store.Prefer(showId, preference);
                                return new { @event = "saved", showId, poster.filename, poster.sourceId, requestId };
                            case "remove":
                                store.Remove(showId);
                                return new { @event = "removed", showId, requestId };
                            default: return null;
                        }
                    });
                    if (result != null) emit(result);
                }
                finally { worker.Release(); }
            }
            catch (Exception error) { Error(error, requestId); }
        }

        static string ImageUrl(byte[] bytes) { return "data:image/jpeg;base64," + Convert.ToBase64String(bytes); }

        void Error(Exception error, object requestId)
        {
            // File-system errors can contain the full original path.
            emit(new { @event = "error", requestId, message = error is InvalidDataException ?
                error.Message : "The poster could not be opened or saved. Check that the file is accessible and try again." });
        }

        async void Pick(bool folder, int scope)
        {
            try
            {
                if (scope != generation || owner.IsDisposed) return;
                string[] paths;
                if (folder)
                {
                    using (var picker = new FolderBrowserDialog { Description = "Choose a folder of concert posters", ShowNewFolderButton = false })
                        paths = picker.ShowDialog(owner) == DialogResult.OK ? new[] { picker.SelectedPath } : null;
                }
                else
                {
                    using (var picker = new OpenFileDialog { Title = "Choose concert posters", Multiselect = true,
                        Filter = "JPEG and PNG posters|*.jpg;*.jpeg;*.png", RestoreDirectory = true })
                        paths = picker.ShowDialog(owner) == DialogResult.OK ? picker.FileNames : null;
                }
                if (scope != generation) return;
                if (paths == null) { emit(new { @event = "cancelled" }); return; }
                var batch = await Task.Run(() => FindFiles(paths, folder));
                if (scope != generation) return;
                selected = batch.files;
                emit(new { @event = "picked", items = selected.Select(pair => new { token = pair.Key,
                    filename = Path.GetFileName(pair.Value) }).OrderBy(item => item.filename, StringComparer.OrdinalIgnoreCase).ToArray(),
                    batch.skipped, batch.truncated });
            }
            catch (Exception error) { if (scope == generation) Error(error, null); }
            finally { picking = false; }
        }

        internal sealed class Batch
        {
            internal readonly Dictionary<string, string> files = new Dictionary<string, string>();
            internal int skipped;
            internal bool truncated;

            internal void Add(string path)
            {
                string ext = Path.GetExtension(path).ToLowerInvariant();
                if (ext != ".png" && ext != ".jpg" && ext != ".jpeg") return;
                var file = new FileInfo(path);
                if (files.Count >= MaxFiles || file.Length < 4 || file.Length > ConcertPosterStore.MaxInput) { skipped++; return; }
                files.Add(Guid.NewGuid().ToString("N"), path);
            }
        }

        internal static Batch FindFiles(string[] paths, bool folder)
        {
            var batch = new Batch();
            var directories = new Stack<string>();
            foreach (var path in paths)
            {
                try
                {
                    if ((File.GetAttributes(path) & FileAttributes.ReparsePoint) != 0) { batch.skipped++; continue; }
                    if (folder) directories.Push(path);
                    else batch.Add(path);
                }
                catch (IOException) { batch.skipped++; }
                catch (UnauthorizedAccessException) { batch.skipped++; }
            }
            int visited = 0;
            while (directories.Count > 0)
            {
                try
                {
                    foreach (var entry in Directory.EnumerateFileSystemEntries(directories.Pop()))
                    {
                        if (++visited > MaxEntries) { batch.truncated = true; batch.skipped++; return batch; }
                        try
                        {
                            var attributes = File.GetAttributes(entry);
                            if ((attributes & FileAttributes.ReparsePoint) != 0) continue;
                            if ((attributes & FileAttributes.Directory) != 0) directories.Push(entry);
                            else batch.Add(entry);
                        }
                        catch (IOException) { batch.skipped++; }
                        catch (UnauthorizedAccessException) { batch.skipped++; }
                    }
                }
                catch (IOException) { batch.skipped++; }
                catch (UnauthorizedAccessException) { batch.skipped++; }
            }
            return batch;
        }
    }
}
