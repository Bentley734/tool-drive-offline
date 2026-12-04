using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using System.Threading;
using System.Threading.Tasks;

namespace ToolDriveOffline
{
    internal sealed class ToolDriveAccountRoute
    {
        internal static readonly Uri Home = new Uri("https://tooldriveproject.net/");

        internal static readonly ToolDriveAccountRoute Account = new ToolDriveAccountRoute(0, 0, "");
        internal readonly long ShowId, SourceId;
        internal readonly string Description;

        private ToolDriveAccountRoute(long showId, long sourceId, string description)
        {
            ShowId = showId;
            SourceId = sourceId;
            Description = description;
        }

        internal async Task<Uri> AddressAsync(CancellationToken token)
        {
            if (this == Account) return Home;
            // The public site's ordinal can change while a stable recording ID remains in the cached catalog.
            int position = await CatalogUpdater.CurrentRatingPositionAsync(ShowId, SourceId, token).ConfigureAwait(false);
            if (position < 0) return null;
            return new Uri(Home, String.Format(CultureInfo.InvariantCulture, "?show={0}&src={1}&view=full", ShowId, position));
        }

        internal static bool Allowed(string value)
        {
            Uri uri;
            return Uri.TryCreate(value, UriKind.Absolute, out uri) && uri.Scheme == Uri.UriSchemeHttps &&
                uri.IsDefaultPort && uri.UserInfo.Length == 0 && String.Equals(uri.IdnHost, Home.Host, StringComparison.OrdinalIgnoreCase);
        }

        private static long ReadId(Dictionary<string, object> body, string key)
        {
            object value;
            long id;
            if (!body.TryGetValue(key, out value) || !(value is int || value is long || value is string)) return 0;
            return Int64.TryParse(Convert.ToString(value, CultureInfo.InvariantCulture), NumberStyles.None,
                CultureInfo.InvariantCulture, out id) && id > 0 ? id : 0;
        }

        internal static ToolDriveAccountRoute Resolve(Catalog catalog, Dictionary<string, object> body)
        {
            object action;
            if (body == null || !body.TryGetValue("action", out action)) return null;
            if (Object.Equals(action, "open")) return Account;
            if (!Object.Equals(action, "rate") || catalog == null || catalog.shows == null) return null;
            long showId = ReadId(body, "showId"), sourceId = ReadId(body, "sourceId");
            if (showId == 0 || sourceId == 0) return null;
            Show show = catalog.shows.FirstOrDefault(item => item.id == showId);
            if (show == null || show.sources == null) return null;
            Source source = show.sources.FirstOrDefault(item => item.id == sourceId && item.status == "OTD");
            if (source == null) return null;
            string description = String.Join(" · ", new[] { show.date, show.venue, source.version, source.taper }
                .Where(value => !String.IsNullOrWhiteSpace(value)));
            return new ToolDriveAccountRoute(showId, sourceId, description);
        }
    }
}
