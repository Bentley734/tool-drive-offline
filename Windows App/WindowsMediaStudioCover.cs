using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.IO;
using System.Linq;
using System.Net;
using System.Net.Http;
using System.Runtime.InteropServices;
using System.Text.RegularExpressions;
using System.Threading;
using System.Threading.Tasks;

namespace ToolDriveOffline
{
    internal sealed partial class WindowsMediaService
    {
        const int StudioCoverInputLimit = 6 * 1024 * 1024;
        const int StudioCoverOutputLimit = 220 * 1024;
        const int StudioCoverOutputEdge = 384;
        static readonly Regex StudioEditionId = new Regex(@"\A[0-9]{1,20}\z", RegexOptions.CultureInvariant);
        static readonly Regex StudioCoverRequestId = new Regex(@"\A[0-9]{1,12}\z", RegexOptions.CultureInvariant);
        readonly object studioCoverLock = new object();
        readonly SemaphoreSlim studioCoverSlots = new SemaphoreSlim(2, 2);
        CancellationTokenSource studioCoverScope = new CancellationTokenSource();
        int studioCoverJobs;
        long studioCoverRevision;

        internal static string StudioCoverPath(string editionId, string thumb)
        {
            if (!StudioEditionId.IsMatch(editionId ?? "") || String.IsNullOrEmpty(thumb)) return null;
            string path = "/library/metadata/" + editionId + "/thumb";
            return thumb == path || (thumb.Length <= path.Length + 21 && thumb.StartsWith(path + "/", StringComparison.Ordinal) &&
                StudioEditionId.IsMatch(thumb.Substring(path.Length + 1))) ? thumb : null;
        }

        void InvalidateStudioCovers()
        {
            Interlocked.Increment(ref studioCoverRevision);
            CancelStudioCovers();
        }

        void CancelStudioCovers()
        {
            CancellationTokenSource previous;
            lock (studioCoverLock)
            {
                previous = studioCoverScope;
                studioCoverScope = new CancellationTokenSource();
            }
            previous.Cancel();
            previous.Dispose();
        }

        async Task StudioCover(Dictionary<string, object> request)
        {
            string requestId = Get(request, "requestId") as string, editionId = Get(request, "editionId") as string;
            if (!StudioCoverRequestId.IsMatch(requestId ?? "") || !StudioEditionId.IsMatch(editionId ?? "")) return;
            string image = "";
            long revision = Interlocked.Read(ref studioCoverRevision);
            Server server;
            var album = studioAlbums.FirstOrDefault(a => a.Id == editionId);
            string path = album == null ? null : StudioCoverPath(editionId, Str(album.Original, "thumb"));
            if (path != null && studioScanComplete && ValidToken(account) && studioServers.TryGetValue(studioServer, out server))
            {
                CancellationTokenSource job = null;
                lock (studioCoverLock)
                {
                    // At most two active requests plus two pending during a scope change.
                    if (!disposed && studioCoverJobs < 4 && revision == Interlocked.Read(ref studioCoverRevision))
                    {
                        job = CancellationTokenSource.CreateLinkedTokenSource(shutdown.Token, studioCoverScope.Token);
                        studioCoverJobs++;
                    }
                }
                if (job != null)
                {
                    bool active = false;
                    try
                    {
                        job.CancelAfter(TimeSpan.FromSeconds(12));
                        await studioCoverSlots.WaitAsync(job.Token);
                        active = true;
                        byte[] data = await WithServer(server, uri => ReadStudioCover(new Uri(uri, path), server.Token, job.Token), job.Token);
                        image = await Task.Run(() => NormalizeStudioCover(data), job.Token);
                        if (job.IsCancellationRequested || revision != Interlocked.Read(ref studioCoverRevision)) image = "";
                    }
                    catch (OperationCanceledException) { }
                    catch (HttpRequestException) { }
                    catch (IOException) { }
                    catch (InvalidDataException) { }
                    catch (ObjectDisposedException) { }
                    finally
                    {
                        lock (studioCoverLock) studioCoverJobs--;
                        if (active) studioCoverSlots.Release();
                        job.Dispose();
                    }
                }
            }
            Send("itoolStudioCoverState", new { editionId, requestId, image });
        }

        async Task<byte[]> ReadStudioCover(Uri uri, string token, CancellationToken ct)
        {
            using (var request = PlexRequest(HttpMethod.Get, uri, token))
            {
                request.Headers.Accept.Clear();
                request.Headers.Accept.ParseAdd("image/jpeg");
                request.Headers.Accept.ParseAdd("image/png");
                using (var response = await http.SendAsync(request, HttpCompletionOption.ResponseHeadersRead, ct).ConfigureAwait(false))
                using (ct.Register(response.Dispose))
                {
                    if (response.StatusCode != HttpStatusCode.OK)
                        throw Problem("The service returned HTTP " + (int)response.StatusCode + ".");
                    if (response.Content.Headers.ContentLength > StudioCoverInputLimit ||
                        response.Content.Headers.ContentEncoding.Any(value => !String.Equals(value, "identity", StringComparison.OrdinalIgnoreCase)))
                        throw Problem("The studio cover exceeded the image limits.");
                    using (var buffer = new MemoryStream())
                    using (var stream = await response.Content.ReadAsStreamAsync().ConfigureAwait(false))
                    {
                        var bytes = new byte[32768];
                        int read;
                        while ((read = await stream.ReadAsync(bytes, 0, bytes.Length, ct).ConfigureAwait(false)) != 0)
                        {
                            if (buffer.Length + read > StudioCoverInputLimit)
                                throw Problem("The studio cover exceeded the image limits.");
                            buffer.Write(bytes, 0, read);
                        }
                        return buffer.ToArray();
                    }
                }
            }
        }

        static readonly byte[] PngSignature = { 137, 80, 78, 71, 13, 10, 26, 10 };

        static uint ReadCoverUInt32(byte[] data, int offset)
        {
            return (uint)data[offset] << 24 | (uint)data[offset + 1] << 16 | (uint)data[offset + 2] << 8 | data[offset + 3];
        }

        static Size StudioCoverDimensions(byte[] data)
        {
            if (data.Length >= 33 && data.Take(8).SequenceEqual(PngSignature) &&
                ReadCoverUInt32(data, 8) == 13 && ReadCoverUInt32(data, 12) == 0x49484452)
            {
                uint width = ReadCoverUInt32(data, 16), height = ReadCoverUInt32(data, 20);
                return width <= Int32.MaxValue && height <= Int32.MaxValue ? new Size((int)width, (int)height) : Size.Empty;
            }
            if (data.Length < 4 || data[0] != 0xff || data[1] != 0xd8) return Size.Empty;
            for (int offset = 2; offset < data.Length && data[offset] == 0xff;)
            {
                while (offset < data.Length && data[offset] == 0xff) offset++;
                if (offset + 2 >= data.Length) break;
                int marker = data[offset++];
                int length = data[offset] << 8 | data[offset + 1];
                if (marker == 0xda || marker == 0xd9 || length < 2 || length > data.Length - offset) break;
                if ((marker == 0xc0 || marker == 0xc1 || marker == 0xc2) && length >= 8)
                    return new Size(data[offset + 5] << 8 | data[offset + 6], data[offset + 3] << 8 | data[offset + 4]);
                offset += length;
            }
            return Size.Empty;
        }

        internal static string NormalizeStudioCover(byte[] data)
        {
            if (data == null || data.Length > StudioCoverInputLimit) return "";
            byte[] resized = ResizeCover(data, 4096, 12L * 1024 * 1024, StudioCoverOutputEdge, StudioCoverOutputLimit);
            return resized == null ? "" : "data:image/jpeg;base64," + Convert.ToBase64String(resized);
        }

        internal static byte[] ResizeCover(byte[] data, int inputEdge, long inputPixels, int outputEdge, int outputLimit, bool orient = false)
        {
            Size original = StudioCoverDimensions(data);
            if (original.Width <= 0 || original.Height <= 0 || original.Width > inputEdge || original.Height > inputEdge ||
                (long)original.Width * original.Height > inputPixels) return null;
            try
            {
                using (var source = new MemoryStream(data, false))
                using (var decoded = Image.FromStream(source, false, true))
                {
                    if (decoded.Size != original) return null;
                    if (orient && decoded.PropertyIdList.Contains(0x0112))
                    {
                        byte[] value = decoded.GetPropertyItem(0x0112).Value;
                        // GDI+ returns the EXIF SHORT in little-endian host order.
                        if (value != null && value.Length >= 2)
                        {
                            var rotation = new[] { RotateFlipType.RotateNoneFlipNone, RotateFlipType.RotateNoneFlipNone,
                                RotateFlipType.RotateNoneFlipX, RotateFlipType.Rotate180FlipNone, RotateFlipType.Rotate180FlipX,
                                RotateFlipType.Rotate90FlipX, RotateFlipType.Rotate90FlipNone, RotateFlipType.Rotate270FlipX,
                                RotateFlipType.Rotate270FlipNone };
                            int orientation = BitConverter.ToUInt16(value, 0);
                            if (orientation >= 2 && orientation <= 8) decoded.RotateFlip(rotation[orientation]);
                        }
                    }
                    original = decoded.Size;
                    double scale = Math.Min(1, (double)outputEdge / Math.Max(original.Width, original.Height));
                    int width = Math.Max(1, (int)Math.Round(original.Width * scale));
                    int height = Math.Max(1, (int)Math.Round(original.Height * scale));
                    using (var bitmap = new Bitmap(width, height, PixelFormat.Format24bppRgb))
                    using (var graphics = Graphics.FromImage(bitmap))
                    using (var output = new MemoryStream())
                    {
                        graphics.Clear(Color.Black);
                        graphics.InterpolationMode = InterpolationMode.HighQualityBicubic;
                        graphics.DrawImage(decoded, 0, 0, width, height);
                        bitmap.Save(output, ImageFormat.Jpeg);
                        return output.Length <= outputLimit ? output.ToArray() : null;
                    }
                }
            }
            catch (ArgumentException) { return null; }
            catch (ExternalException) { return null; }
            catch (OutOfMemoryException) { return null; } // GDI+ also reports malformed images this way.
        }
    }
}
