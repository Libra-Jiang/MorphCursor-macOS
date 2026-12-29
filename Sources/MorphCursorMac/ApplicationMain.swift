import AppKit

@main
struct MorphCursorApplication {
    @MainActor
    static func main() {
        let arguments = CommandLine.arguments
        if let guardExit = CursorRecoveryGuard.runIfRequested(arguments: arguments) {
            exit(guardExit)
        }
        if let diagnosticExit = DiagnosticsCLI.runIfRequested(arguments: arguments) {
            exit(diagnosticExit)
        }
        if let updateExit = UpdateCLI.runIfRequested(arguments: arguments) {
            exit(updateExit)
        }

        let trial = arguments.contains("--hybrid-trial")
        let instanceGuard = SingleInstanceGuard()
        do {
            guard try instanceGuard.acquire(wakeExisting: !trial && !arguments.contains("--hybrid-check")) else {
                if trial || arguments.contains("--hybrid-check") {
                    print("Hybrid check skipped: another instance is running")
                    exit(2)
                }
                exit(0)
            }
        } catch {
            fputs("MorphCursor: \(error.localizedDescription)\n", stderr)
            exit(1)
        }

        let application = NSApplication.shared
        if trial {
            application.setActivationPolicy(.accessory)
            let result = HybridTrial.run()
            instanceGuard.release()
            exit(result)
        }
        if arguments.contains("--hybrid-check") {
            application.setActivationPolicy(.prohibited)
            let result = NativeCursorSession.checkNativeReadback()
            instanceGuard.release()
            exit(result)
        }
        let delegate = AppDelegate(arguments: arguments)
        delegate.singleInstanceGuard = instanceGuard
        instanceGuard.onWakeRequest = { [weak delegate] in
            delegate?.openSettings()
        }
        application.delegate = delegate
        application.setActivationPolicy(.accessory)
        application.run()
    }
}
