using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Security;
using System.Text;

namespace ToolDriveOffline
{
    internal sealed partial class WindowsMediaService
    {
        const string IncompleteRecording = "incomplete";
        const string InaccessibleRecording = "inaccessible";

        static bool InventorySourceId(string name, out long id)
        {
            return Int64.TryParse(name, NumberStyles.AllowLeadingSign, CultureInfo.InvariantCulture, out id) &&
                id != 0 && id >= -9007199254740991L && id <= 9007199254740991L &&
                name == id.ToString(CultureInfo.InvariantCulture);
        }

        bool LibraryRootIsAbsent()
        {
            try { File.GetAttributes(LibraryRoot); return false; }
            catch (FileNotFoundException) { }
            catch (DirectoryNotFoundException) { }
            // A missing Recordings folder is an empty library only when its profile is accessible.
            RequireInventoryEntry(root, true);
            return !Directory.EnumerateFileSystemEntries(root).Any(path =>
                String.Equals(Path.GetFileName(path), "Recordings", StringComparison.OrdinalIgnoreCase));
        }

        static void RequireInventoryEntry(string path, bool directory)
        {
            var attributes = File.GetAttributes(path);
            if ((attributes & (FileAttributes.ReparsePoint | FileAttributes.Offline)) != 0 ||
                ((attributes & FileAttributes.Directory) != 0) != directory)
                throw new IOException("The recording entry is not a regular file or directory.");
        }

        static bool UnattributedInventory(string path, string name, HashSet<string> names, Dictionary<long, string> issues)
        {
            try
            {
                var attributes = File.GetAttributes(path);
                if ((attributes & (FileAttributes.ReparsePoint | FileAttributes.Offline)) != 0) return true;
                if ((attributes & FileAttributes.Directory) == 0) return false;
                Guid stage;
                if (name.StartsWith(".incoming-", StringComparison.Ordinal) &&
                    Guid.TryParseExact(name.Substring(".incoming-".Length), "N", out stage)) return false;
                if (name.EndsWith(".previous", StringComparison.OrdinalIgnoreCase))
                {
                    string original = Path.GetFileNameWithoutExtension(name);
                    long id;
                    if (InventorySourceId(original, out id))
                    {
                        if (id > 0 && !names.Contains(original)) issues[id] = InaccessibleRecording;
                        return false;
                    }
                }
                // An ordinary unrelated folder is not a saved recording. A manifest we cannot
                // attribute to a canonical source path makes absence assertions unreliable.
                return Directory.EnumerateFileSystemEntries(path).Any(entry =>
                    String.Equals(Path.GetFileName(entry), "recording.json", StringComparison.OrdinalIgnoreCase));
            }
            catch (IOException) { return true; }
            catch (UnauthorizedAccessException) { return true; }
            catch (SecurityException) { return true; }
        }

        static string InspectSavedRecording(string folder, long id, out Recording recording, out long size, out DateTime updated)
        {
            recording = null;
            size = 0;
            updated = DateTime.MinValue;
            try
            {
                RequireInventoryEntry(folder, true);
                string manifest = Path.Combine(folder, "recording.json");
                RequireInventoryEntry(manifest, false);
                using (var file = File.OpenRead(manifest))
                using (var reader = new StreamReader(file, Encoding.UTF8))
                {
                    if (file.Length > 1024 * 1024) return IncompleteRecording;
                    recording = ParseRecording(reader.ReadToEnd());
                }
                if (recording.sourceId != id) return InaccessibleRecording;

                bool missing = false;
                foreach (var track in recording.tracks)
                {
                    try
                    {
                        string path = Path.Combine(folder, track.file);
                        RequireInventoryEntry(path, false);
                        using (var audio = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete))
                        {
                            long bytes = audio.Length;
                            missing |= bytes == 0;
                            size += bytes;
                        }
                    }
                    catch (FileNotFoundException) { missing = true; }
                    catch (DirectoryNotFoundException) { missing = true; }
                }
                updated = Directory.GetLastWriteTimeUtc(folder);
                return missing ? IncompleteRecording : null;
            }
            catch (FileNotFoundException) { return IncompleteRecording; }
            catch (DirectoryNotFoundException) { return IncompleteRecording; }
            catch (InvalidDataException) { return IncompleteRecording; }
            catch (ArgumentException) { return IncompleteRecording; }
            catch (InvalidOperationException) { return IncompleteRecording; }
            catch (IOException) { return InaccessibleRecording; }
            catch (UnauthorizedAccessException) { return InaccessibleRecording; }
            catch (SecurityException) { return InaccessibleRecording; }
        }
    }
}
