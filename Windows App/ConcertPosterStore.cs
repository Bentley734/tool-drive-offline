using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Text;

namespace ToolDriveOffline
{
    // One atomic file per show keeps the artwork, filename and preference in sync.
    // Listing the wall only reads the headers. The JPEG bytes load on demand.
    internal sealed class ConcertPosterStore
    {
        internal const int MaxInput = 20 * 1024 * 1024, MaxOutput = 768 * 1024;
        const int FileSignature = 0x31505743; // CWP1
        readonly string folder;

        internal ConcertPosterStore(string profile) { folder = Path.Combine(profile, "ConcertPosters"); }

        internal sealed class Poster
        {
            public long showId { get; set; }
            public long? sourceId { get; set; }
            public string filename { get; set; }
            internal byte[] jpeg;
        }

        string FilePath(long id)
        {
            if (id < 1) throw new InvalidDataException("Choose a show from the archive.");
            return Path.Combine(folder, id.ToString(CultureInfo.InvariantCulture) + ".poster");
        }

        internal Poster[] List()
        {
            if (!Directory.Exists(folder)) return new Poster[0];
            var items = new List<Poster>();
            foreach (var path in Directory.EnumerateFiles(folder, "*.poster"))
            {
                long id;
                if (!Int64.TryParse(Path.GetFileNameWithoutExtension(path), NumberStyles.None,
                    CultureInfo.InvariantCulture, out id) || id < 1 || path != FilePath(id)) continue;
                try { items.Add(Read(id, false)); }
                catch (InvalidDataException) { }
                catch (EndOfStreamException) { }
            }
            return items.ToArray();
        }

        internal Poster Read(long id, bool image)
        {
            using (var file = File.OpenRead(FilePath(id)))
            using (var reader = new BinaryReader(file, Encoding.UTF8))
            {
                if (file.Length > MaxOutput + 2048 || reader.ReadInt32() != FileSignature)
                    throw new InvalidDataException("This saved poster cannot be read by this version of iTool.");
                long sourceId = reader.ReadInt64();
                string name = reader.ReadString();
                int count = reader.ReadInt32();
                if (sourceId < 0 || name.Length < 1 || name.Length > 255 || name != Path.GetFileName(name) ||
                    count < 4 || count > MaxOutput || file.Length - file.Position != count)
                    throw new InvalidDataException("This saved poster is incomplete.");
                return new Poster { showId = id, sourceId = sourceId == 0 ? (long?)null : sourceId, filename = name,
                    jpeg = image ? reader.ReadBytes(count) : null };
            }
        }

        internal static byte[] Thumbnail(string path)
        {
            if ((File.GetAttributes(path) & FileAttributes.ReparsePoint) != 0)
                throw new InvalidDataException("Select the original image file.");
            using (var file = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.Read))
            using (var reader = new BinaryReader(file))
            {
                if (file.Length < 4 || file.Length > MaxInput)
                    throw new InvalidDataException("Choose a JPEG or PNG up to 20 MiB.");
                byte[] image = WindowsMediaService.ResizeCover(reader.ReadBytes((int)file.Length), 30000, 100000000, 960, MaxOutput, true);
                if (image == null) throw new InvalidDataException("This poster could not be read. Choose a JPEG or PNG up to 100 megapixels.");
                return image;
            }
        }

        internal Poster Assign(long id, string path, long? sourceId)
        {
            byte[] image = Thumbnail(path);
            if (!sourceId.HasValue && File.Exists(FilePath(id))) sourceId = Read(id, false).sourceId;
            var poster = new Poster { showId = id, filename = Path.GetFileName(path), sourceId = sourceId, jpeg = image };
            Save(poster);
            return poster;
        }

        internal Poster Prefer(long id, long? sourceId)
        {
            Poster poster = Read(id, true);
            poster.sourceId = sourceId;
            Save(poster);
            return poster;
        }

        void Save(Poster poster)
        {
            Directory.CreateDirectory(folder);
            string path = FilePath(poster.showId);
            string temp = Path.Combine(folder, Guid.NewGuid().ToString("N") + ".tmp");
            try
            {
                using (var stream = new FileStream(temp, FileMode.CreateNew, FileAccess.Write, FileShare.None))
                using (var writer = new BinaryWriter(stream))
                {
                    writer.Write(FileSignature);
                    writer.Write(poster.sourceId.GetValueOrDefault());
                    writer.Write(poster.filename);
                    writer.Write(poster.jpeg.Length);
                    writer.Write(poster.jpeg);
                    writer.Flush();
                    stream.Flush(true);
                }
                if (File.Exists(path)) File.Replace(temp, path, null);
                else File.Move(temp, path);
            }
            finally { if (File.Exists(temp)) File.Delete(temp); }
        }

        internal void Remove(long id) { if (Directory.Exists(folder)) File.Delete(FilePath(id)); }
    }
}
