using System;
using System.Collections.Generic;
using System.IO;
using System.Reflection;
using System.Threading.Tasks;
using System.Web.Script.Serialization;
using Microsoft.Web.WebView2.Core;

namespace ToolDriveOffline
{
    // The session and the site's requests stay inside the dedicated account browser.
    internal sealed class ToolDriveReviewService
    {
        internal sealed class Result
        {
            public string state { get; set; }
            public string message { get; set; }
            public int? rating { get; set; }
            public string review { get; set; }
            public string account { get; set; }
        }

        private readonly string script;
        private readonly JavaScriptSerializer json = new JavaScriptSerializer();

        internal ToolDriveReviewService()
        {
            using (Stream stream = Assembly.GetExecutingAssembly().GetManifestResourceStream("Desktop.tool-drive-review.js"))
            using (var reader = new StreamReader(stream))
                script = reader.ReadToEnd();
        }

        internal async Task<Result> Run(CoreWebView2 browser, ToolDriveAccountRoute target, string account = null,
            int rating = 0, string review = null)
        {
            if (!ToolDriveAccountRoute.Allowed(browser.Source)) throw new InvalidOperationException();
            var request = new Dictionary<string, object> {
                { "action", account == null ? "read" : "submit" }, { "showId", target.ShowId }, { "sourceId", target.SourceId }
            };
            if (account != null)
            {
                request.Add("account", account);
                request.Add("rating", rating);
                request.Add("review", review);
            }
            string args = json.Serialize(request).Replace("\u2028", "\\u2028").Replace("\u2029", "\\u2029");
            string expression = "(async function(request){if(window!==window.top || location.origin!=='https://tooldriveproject.net')" +
                "return {state:'error'};\n" + script + "\n})(" + args + ")";
            // Runtime.evaluate can await a Promise without installing any site-to-native message handlers.
            string reply = await browser.CallDevToolsProtocolMethodAsync("Runtime.evaluate", json.Serialize(new {
                expression = expression, awaitPromise = true, returnByValue = true
            }));
            var response = json.Deserialize<Dictionary<string, object>>(reply);
            object raw, value;
            if (response == null || response.ContainsKey("exceptionDetails") || !response.TryGetValue("result", out raw))
                throw new InvalidDataException();
            var result = raw as Dictionary<string, object>;
            if (result == null || !result.TryGetValue("value", out value)) throw new InvalidDataException();
            var data = json.ConvertToType<Result>(value);
            if (data == null || String.IsNullOrEmpty(data.state)) throw new InvalidDataException();
            return data;
        }
    }
}
