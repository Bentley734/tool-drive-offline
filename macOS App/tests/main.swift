import Foundation
import CryptoKit
let root = URL(fileURLWithPath: CommandLine.arguments[1])
let scratch = URL(fileURLWithPath: CommandLine.arguments[2])
try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
func require(_ condition: Bool, _ message: String) throws { if !condition { throw UpdateError(message) } }
func rejects(_ message: String, _ block: () throws -> Void) throws {
    var rejected = false
    do { try block() } catch { rejected = true }
    try require(rejected, message)
}
func checkLaunchRefresh() throws {
    var pathChanged: ((Bool) -> Void)?
    var checks = 0, watches = 0, stops = 0
    let launch = LaunchCatalogRefresh { notify in
        watches += 1
        pathChanged = notify
        return { stops += 1 }
    }
    launch.whenOnline { checks += 1 }
    launch.whenOnline { checks += 1 }
    pathChanged?(false)
    try require(watches == 1 && checks == 0, "Offline launch should wait without fetching")
    pathChanged?(true)
    pathChanged?(false)
    pathChanged?(true)
    launch.whenOnline { checks += 1 }
    try require(checks == 1 && watches == 1 && stops == 1, "Reconnect should check once and release the observer")

    let manual = LaunchCatalogRefresh { notify in
        pathChanged = notify
        return { stops += 1 }
    }
    manual.whenOnline { checks += 1 }
    manual.cancel()
    pathChanged?(true)
    manual.whenOnline { checks += 1 }
    try require(checks == 1 && stops == 2, "Manual refresh should consume a pending launch check")

    // A satisfied interface can still lead to an unreachable archive or invalid response.
    var rejectedUpdate = false
    let initialOnline = LaunchCatalogRefresh { notify in
        notify(true)
        return { stops += 1 }
    }
    initialOnline.whenOnline {
        checks += 1
        rejectedUpdate = (try? CatalogUpdate.constant(Data(), "SHOWS")) == nil
    }
    initialOnline.whenOnline { checks += 1 }
    try require(rejectedUpdate && checks == 2 && stops == 3, "An unsuccessful online launch must not repeat")
}
func checkDeviceReleaseNotices() throws {
    let repository = "https://github.com/Bentley734/tool-drive-offline"
    let tag = "v3.0.23"
    let ios = "Tool.Drive.Offline.iOS.Unsigned.ipa"
    let tv = "Tool.Drive.Offline.tvOS.Unsigned.ipa"
    let page = repository + "/releases/tag/" + tag
    let assets = [ios, tv].map { name in
        ["name": name, "state": "uploaded", "browser_download_url": repository + "/releases/download/" + tag + "/" + name]
    }
    let release: [String: Any] = ["draft": false, "prerelease": false, "tag_name": tag, "html_url": page, "assets": assets]
    func notice(_ changes: [String: Any] = [:], current: String = "3.0.9", package: String = ios) throws -> DeviceReleaseNotice? {
        let data = try JSONSerialization.data(withJSONObject: release.merging(changes) { _, new in new })
        return try DeviceReleaseNotice.available(in: data, current: current, package: package)
    }
    for name in [ios, tv] {
        let available = try notice(package: name)
        try require(available?.version == "3.0.23" && available?.url.absoluteString == page, "Open the matching device release")
    }
    try require(try notice(current: "3.0.23") == nil && notice(current: "4.0.1") == nil, "Only announce upgrades")
    for change: [String: Any] in [["draft": true], ["prerelease": true], ["html_url": "https://example.com/release"],
                                  ["tag_name": "v3.0.23-beta.1"], ["assets": [assets[1]]], ["assets": [assets[0], assets[0]]],
                                  ["assets": [assets[0].merging(["state": "new"]) { _, new in new }]],
                                  ["assets": [assets[0].merging(["browser_download_url": "https://example.com/app.ipa"]) { _, new in new }]]] {
        try require(try notice(change) == nil, "Ignore unverified or unavailable device packages")
    }
}
try checkDeviceReleaseNotices()
try checkLaunchRefresh()
print("PASS online/offline launch, reconnection, manual takeover and one catalog check per launch")
let bundled = try JSONSerialization.jsonObject(with: Data(contentsOf: root.appendingPathComponent("catalog.json"))) as! [String: Any]
try CatalogUpdate.validate(bundled)
try CatalogUpdate.protect(bundled, bundled)
try require(CatalogUpdate.summary(bundled, bundled) == "Your catalog is up to date.", "Unchanged catalog")
var partial = bundled; partial["shows"] = Array((bundled["shows"] as! [[String: Any]]).prefix(30))
try rejects("Reject incomplete snapshot") { try CatalogUpdate.protect(bundled, partial) }
try rejects("Reject malformed constant") { _ = try CatalogUpdate.constant(Data("const SHOWS = [{broken];".utf8), "SHOWS") }
try rejects("Reject executable metadata") { _ = try CatalogUpdate.constant(Data("const SHOWS = alert('bad');".utf8), "SHOWS") }
let escaped = try CatalogUpdate.constant(Data("const SHOWS = [{\"text\":\"bracket } and \\\" quoted\"}];".utf8), "SHOWS") as! [[String: String]]
try require(escaped.count == 1, "Quoted bracket parsing")
try require(!CatalogUpdate.clean("https://example.com/file https://host/x").contains("https"), "URL stripping")
let operation = UpdateOperation(); operation.cancel()
try rejects("Cancellation") { try operation.check() }
func releaseJSON(version: String = "1.5.0", digest: String = "sha256:" + String(repeating: "a", count: 64), url: String? = nil, name: String = AppUpdate.assetName) throws -> Data {
    try CatalogUpdate.serialize(["draft": false,"prerelease":false,"tag_name":"v"+version,"html_url":AppUpdate.repository+"/releases/tag/v"+version,"assets":[["name":name,"digest":digest,"size":100,"browser_download_url":url ?? AppUpdate.repository+"/releases/download/v"+version+"/"+name]]])
}
try require(try AppUpdate.parse(releaseJSON(), current: "1.4.0") != nil, "Accept new release")
try require(try AppUpdate.parse(releaseJSON(version:"1.4.0"), current: "1.4.0") == nil, "Ignore current release")
try rejects("Reject wrong repository") { _ = try AppUpdate.parse(releaseJSON(url:"https://example.com/bad.zip"),current:"1.4.0") }
try rejects("Reject missing digest") { _ = try AppUpdate.parse(releaseJSON(digest:""),current:"1.4.0") }
try rejects("Reject Windows package") { _ = try AppUpdate.parse(releaseJSON(name:"Tool.Drive.Offline.exe"),current:"1.4.0") }
let release = try AppUpdate.parse(releaseJSON(), current:"1.4.0")!
try rejects("Reject corrupted bytes") { try AppUpdate.verify(Data("wrong".utf8),release:release) }
let archive = try Data(contentsOf: root.appendingPathComponent("macOS App/dist/Tool.Drive.Offline.macOS.zip"))
let hash = SHA256.hash(data:archive).map { String(format:"%02x",$0) }.joined()
let buildVersion = try String(contentsOf: root.appendingPathComponent("macOS App/VERSION"), encoding: .utf8)
    .trimmingCharacters(in: .whitespacesAndNewlines)
let fixture = MacRelease(version:buildVersion,url:URL(string:"https://example.com")!,digest:hash,size:archive.count)
let candidate = try AppUpdate.stage(archive,release:fixture,directory:scratch.appendingPathComponent("stage"))
try require(FileManager.default.fileExists(atPath:candidate.path), "Verified bundle staging")
try rejects("Reject bundle version mismatch") { _ = try AppUpdate.stage(archive,release:MacRelease(version:"9.0.0",url:fixture.url,digest:hash,size:archive.count),directory:scratch.appendingPathComponent("wrong-version")) }
if CommandLine.arguments.contains("--live") {
    let fetch = UpdateOperation()
    let blobs = try CatalogUpdate.files.map { try fetch.fetch(URL(string:"https://tooldriveproject.net/data/"+$0)!,limit:16*1024*1024) }
    let catalog = try CatalogUpdate.compile(blobs,date:"2026-11-24")
    try CatalogUpdate.validate(catalog); try CatalogUpdate.protect(bundled,catalog)
    for (index,name) in CatalogUpdate.files.enumerated() { try blobs[index].write(to:scratch.appendingPathComponent(name)) }
    try CatalogUpdate.serialize(catalog).write(to:scratch.appendingPathComponent("swift-catalog.json"))
    let metadata = try fetch.fetch(URL(string:"https://api.github.com/repos/Bentley734/tool-drive-offline/releases/latest")!,limit:2*1024*1024)
    _ = try AppUpdate.parse(metadata,current:"1.4.0")
    print("PASS live catalog import and GitHub release check: \(CatalogUpdate.summary(bundled,catalog))")
}
print("PASS catalog validation, partial snapshots, inert parsing, cancellation, release identity, digest rejection, signed bundle staging, wrong-version rejection")
