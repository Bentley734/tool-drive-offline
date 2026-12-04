import Foundation

// Owns a check from release discovery through the user's decision and verified install.
// All state and UI callbacks are main-thread only. Network and staging work run off-thread.
final class MacAppUpdater {
    enum State {
        case checking, current, canceled
        case available(String), deferred(String), downloading(String)
        case checkFailed(String), downloadFailed(String), installFailed(String)
    }

    struct VerifiedPackage {
        let app: URL
        let discard: () -> Void
    }

    typealias Check = (UpdateOperation) throws -> MacRelease?
    typealias Stage = (MacRelease, UpdateOperation) throws -> VerifiedPackage
    typealias Offer = (MacRelease, @escaping (Bool) -> Void) -> Void

    private let check: Check
    private let stage: Stage
    private let offer: Offer
    private let install: (URL) throws -> Void
    private let report: (State) -> Void
    private var operation: UpdateOperation?
    private var staged: URL?
    private var installing = false

    init(check: @escaping Check, stage: @escaping Stage, offer: @escaping Offer,
         install: @escaping (URL) throws -> Void, report: @escaping (State) -> Void) {
        self.check = check
        self.stage = stage
        self.offer = offer
        self.install = install
        self.report = report
    }

    func checkForRelease() {
        guard operation == nil, staged == nil else { return }
        let request = UpdateOperation()
        operation = request
        report(.checking)
        DispatchQueue.global(qos: .utility).async {
            let result = Result { try self.check(request) }
            DispatchQueue.main.async {
                guard self.operation === request else { return }
                switch result {
                case .success(let release?):
                    self.report(.available(release.version))
                    self.offer(release) { accepted in
                        guard self.operation === request else { return }
                        // Retire the check so a repeated response cannot start another download.
                        self.operation = nil
                        if accepted { self.download(release) }
                        else { self.report(.deferred(release.version)) }
                    }
                case .success(nil):
                    self.operation = nil
                    self.report(.current)
                case .failure(let error):
                    self.operation = nil
                    self.report(.checkFailed(error.localizedDescription))
                }
            }
        }
    }

    func performManualAction() {
        guard !installing else { return }
        if operation != nil {
            cancel()
            report(.canceled)
        } else if let staged {
            installStaged(staged)
        } else {
            checkForRelease()
        }
    }

    func cancel() {
        operation?.cancel()
        operation = nil
    }

    private func download(_ release: MacRelease) {
        let request = UpdateOperation()
        operation = request
        report(.downloading(release.version))
        DispatchQueue.global(qos: .utility).async {
            let result = Result { try self.stage(release, request) }
            DispatchQueue.main.async {
                guard self.operation === request else {
                    if case .success(let package) = result {
                        DispatchQueue.global(qos: .utility).async { package.discard() }
                    }
                    return
                }
                self.operation = nil
                switch result {
                case .success(let package):
                    self.staged = package.app
                    self.installStaged(package.app)
                case .failure(let error):
                    self.report(.downloadFailed(error.localizedDescription))
                }
            }
        }
    }

    private func installStaged(_ candidate: URL) {
        guard !installing else { return }
        installing = true
        do { try install(candidate) }
        catch {
            installing = false
            report(.installFailed(error.localizedDescription))
        }
    }
}
