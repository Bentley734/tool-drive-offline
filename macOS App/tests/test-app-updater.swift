import Foundation

@main
struct AppUpdaterChecks {
    static let release = MacRelease(version: "3.0.23", url: URL(fileURLWithPath: "/unused"), digest: "", size: 1)
    static let candidate = URL(fileURLWithPath: "/test/verified.app")
    static func wait(_ condition: () -> Bool) {
        let deadline = Date().addingTimeInterval(5)
        while !condition(), Date() < deadline { _ = RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.01)) }
        precondition(condition(), "App updater did not reach the expected state")
    }

    static func main() {
        var states = [MacAppUpdater.State]()
        var offers = 0, stages = 0, installs = 0
        var respond: ((Bool) -> Void)?
        var stageFails = false, installFails = false, upToDate = true
        var stageGate: DispatchSemaphore?
        let stageStarted = DispatchSemaphore(value: 0)
        let stageFinished = DispatchSemaphore(value: 0)
        let discarded = DispatchSemaphore(value: 0)

        let updater = MacAppUpdater(check: { _ in upToDate ? nil : release }, stage: { selected, _ in
            precondition(selected.version == release.version)
            stages += 1
            let shouldFail = stageFails
            if let gate = stageGate {
                stageStarted.signal()
                precondition(gate.wait(timeout: .now() + 5) == .success)
                stageFinished.signal()
            }
            if shouldFail { throw UpdateError("Verification failed") }
            return MacAppUpdater.VerifiedPackage(app: candidate) { discarded.signal() }
        }, offer: { selected, reply in
            precondition(Thread.isMainThread && selected.version == release.version)
            offers += 1
            respond = reply
        }, install: { url in
            precondition(Thread.isMainThread && url == candidate)
            installs += 1
            if installFails { throw UpdateError("Installation failed") }
        }, report: {
            precondition(Thread.isMainThread)
            states.append($0)
        })

        updater.checkForRelease()
        updater.checkForRelease()
        wait { if case .current = states.last { return true }; return false }
        precondition(offers == 0 && stages == 0 && installs == 0 && states.count == 2)

        upToDate = false
        updater.performManualAction()
        wait { offers == 1 }
        precondition(stages == 0 && installs == 0)
        let firstReply = respond!
        firstReply(false)
        firstReply(true)
        guard case .deferred(release.version) = states.last else { preconditionFailure("Later should defer this release") }
        precondition(stages == 0 && installs == 0)

        updater.checkForRelease()
        wait { offers == 2 }
        updater.performManualAction()
        respond?(true)
        guard case .canceled = states.last else { preconditionFailure("An obsolete confirmation must be ignored") }
        precondition(stages == 0 && installs == 0)

        stageGate = DispatchSemaphore(value: 0)
        updater.checkForRelease()
        wait { offers == 3 }
        respond?(true)
        precondition(stageStarted.wait(timeout: .now() + 5) == .success)
        updater.performManualAction()
        stageGate!.signal()
        precondition(stageFinished.wait(timeout: .now() + 5) == .success)
        stageGate = nil
        var didDiscard = false
        wait {
            if !didDiscard { didDiscard = discarded.wait(timeout: .now()) == .success }
            return didDiscard
        }

        stageFails = true
        updater.performManualAction()
        wait { offers == 4 }
        respond?(true)
        wait { if case .downloadFailed = states.last { return true }; return false }
        precondition(installs == 0 && stages == 2)

        stageFails = false
        installFails = true
        updater.performManualAction()
        wait { offers == 5 }
        let finalReply = respond!
        finalReply(true)
        finalReply(true)
        updater.checkForRelease()
        wait { if case .installFailed = states.last { return true }; return false }
        precondition(installs == 1 && stages == 3)

        installFails = false
        updater.performManualAction()
        updater.performManualAction()
        updater.checkForRelease()
        precondition(installs == 2 && stages == 3 && offers == 5)
        print("PASS app update check, consent, Later, cancellation, verified install, retry and duplicate protection")
    }
}
