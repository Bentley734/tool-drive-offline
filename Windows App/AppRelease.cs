using System;

namespace ToolDriveOffline
{
    public sealed class AppRelease
    {
        public Version Version { get; set; }
        public string TagName { get; set; }
        public string AssetUrl { get; set; }
        public string Sha256 { get; set; }
        public string ReleasePageUrl { get; set; }
        public long Size { get; set; }
    }
}
