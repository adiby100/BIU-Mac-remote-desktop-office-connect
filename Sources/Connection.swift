import AppKit
import Foundation

enum Phase: Equatable {
    case idle
    case oldTunnel
    case working(String)
    case password(retry: Bool)
    case code(retry: Bool)
    case trust(fingerprint: String)
    case connected(computerAnswers: Bool)
    case failed(title: String, detail: String)
}

final class Connection: ObservableObject {
    static let gateway = "vpn.esc.biu.ac.il"
    static let gatewayPort = "2222"
    static let guide = URL(string: "https://oren.biu.ac.il/he/network/remote/faculty/")!
    static let windowsAppID = "com.microsoft.rdc.macos"

    /// The gateway to look for when searching for leftover tunnels. Tests change it.
    static var tunnelGateway = gateway

    @Published private(set) var phase: Phase = .idle
    private(set) var port = 13389

    private var username = ""
    private var computer = ""
    private var process: Process?
    private var channel: PromptChannel?
    private var errors = ""
    private var savedPasswordUsed = false
    private var skipSavedPassword = false
    private var askedPassword = false
    private var askedCode = false
    private var passwordToSave: String?

    // The server hangs up if sign-in takes too long, and ssh only notices once an answer is sent.
    // The answers stay in memory until sign-in ends, so the app can reconnect once and resend them.
    static var signInLimit: TimeInterval = 30
    private var typedPassword: String?
    private var typedCode: String?
    private var resending = false
    private var alreadyResent = false
    private var startedAt = Date()

    private func forgetAnswers() {
        typedPassword = nil
        typedCode = nil
        passwordToSave = nil
        resending = false
    }

    var sshPath: String {
        #if TESTING
        if let path = ProcessInfo.processInfo.environment["TEST_SSH"] { return path }
        #endif
        return "/usr/bin/ssh"
    }

    var isActive: Bool { process != nil }

    // MARK: Input checks

    /// "name" or "name@biu.ac.il" -> "name"
    static func shortName(_ text: String) -> String {
        String(text.trimmingCharacters(in: .whitespaces).split(separator: "@").first ?? "")
    }

    static func isValidUser(_ text: String) -> Bool {
        shortName(text).range(of: "^[A-Za-z0-9][A-Za-z0-9._-]*$", options: .regularExpression) != nil
    }

    static func isValidAddress(_ text: String) -> Bool {
        var address = in_addr()
        return text.split(separator: ".").count == 4 && inet_pton(AF_INET, text, &address) == 1
    }

    // MARK: Connect / disconnect

    func connect(user: String, computer address: String) {
        guard process == nil else { return }
        username = Self.shortName(user)
        computer = address.trimmingCharacters(in: .whitespaces)
        if OldTunnels.running(gateway: Self.tunnelGateway).isEmpty { start() } else { phase = .oldTunnel }
    }

    func closeOldTunnelAndConnect() {
        phase = .working("Closing the old connection…")
        DispatchQueue.global().async { [weak self] in
            let closed = OldTunnels.close(gateway: Self.tunnelGateway)
            DispatchQueue.main.async {
                guard let self, self.process == nil, case .working = self.phase else { return }
                if closed { self.start() } else {
                    self.phase = .failed(title: "Couldn't close the old connection",
                                         detail: "It's still running. Restart your Mac, then try again.")
                }
            }
        }
    }

    private func start(resend: Bool = false) {
        if !resend { forgetAnswers(); alreadyResent = false }
        resending = resend
        startedAt = Date()
        errors = ""
        askedPassword = false
        askedCode = false
        if !resend { savedPasswordUsed = false }
        phase = .working(resend ? "Reconnecting…" : "Contacting the university…")

        guard let free = Port.firstFree(from: 13389),
              let channel = PromptChannel(onPrompt: { [weak self] in self?.handle(prompt: $0) }) else {
            phase = .failed(title: "Couldn't start", detail: "Your Mac couldn't prepare the connection. Restart the app and try again.")
            return
        }
        port = free

        let ssh = Process()
        ssh.executableURL = URL(fileURLWithPath: sshPath)
        ssh.arguments = [
            "-F", "/dev/null", "-N", "-T",
            "-o", "ExitOnForwardFailure=yes",
            "-o", "StrictHostKeyChecking=ask",
            "-o", "PreferredAuthentications=keyboard-interactive",
            "-o", "ConnectTimeout=15",
            "-o", "ServerAliveInterval=30",
            "-o", "ServerAliveCountMax=3",
            "-L", "127.0.0.1:\(port):\(computer):3389",
            "-l", username,   // the server rejects the @biu.ac.il form
            "-p", Self.gatewayPort, Self.gateway,
        ]
        var environment = ProcessInfo.processInfo.environment
        environment["SSH_ASKPASS"] = Bundle.main.executablePath
        environment["SSH_ASKPASS_REQUIRE"] = "force"
        environment[Askpass.envKey] = channel.directory
        ssh.environment = environment
        ssh.standardInput = FileHandle.nullDevice
        ssh.standardOutput = FileHandle.nullDevice
        let pipe = Pipe()
        ssh.standardError = pipe
        pipe.fileHandleForReading.readabilityHandler = { [weak self, weak ssh] handle in
            let data = handle.availableData
            if data.isEmpty { handle.readabilityHandler = nil; return }
            DispatchQueue.main.async {
                guard let self, let ssh, self.process === ssh else { return }
                self.errors = String((self.errors + String(decoding: data, as: UTF8.self)).suffix(8000))
            }
        }
        ssh.terminationHandler = { [weak self] finished in
            // A moment for the last error text to arrive.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { self?.ended(finished) }
        }
        do {
            try ssh.run()
        } catch {
            channel.close()
            phase = .failed(title: "Couldn't start", detail: error.localizedDescription)
            return
        }
        process = ssh
        self.channel = channel
        waitForTunnel(ssh)
    }

    func disconnect() {
        guard let ssh = process else { phase = .idle; return }
        process = nil
        forgetAnswers()
        channel?.refuse()
        channel?.close()
        channel = nil
        ssh.terminate()
        phase = .idle
    }

    // MARK: Questions from ssh

    private func handle(prompt: String) {
        guard process != nil else { return }
        let text = prompt.lowercased()
        if text.contains("(yes/no") {
            let match = prompt.range(of: "SHA256:[A-Za-z0-9+/=]+", options: .regularExpression)
            phase = .trust(fingerprint: match.map { String(prompt[$0]) } ?? prompt)
            return
        }
        // "One-time password" is a code, so look for code words first.
        let codeWords = ["one-time", "one time", "otp", "oath", "code", "token", "verification", "authenticator"]
        // Ignore the "(user@host)" prefix when looking for them.
        let question = text.replacingOccurrences(of: "^\\([^)]*\\)", with: "", options: .regularExpression)
        let isCode = codeWords.contains { question.contains($0) } || (askedPassword && !question.contains("password"))
        if isCode {
            if resending, !askedCode, let code = typedCode {
                askedCode = true
                channel?.answer(code)
                return
            }
            phase = .code(retry: askedCode)
            askedCode = true
        } else {
            let retry = askedPassword
            askedPassword = true
            if resending, !retry, let password = typedPassword {
                channel?.answer(password)
                return
            }
            if retry {
                resending = false
                skipSavedPassword = true
                passwordToSave = nil
            } else if !skipSavedPassword, let saved = Keychain.password(for: username) {
                savedPasswordUsed = true
                typedPassword = saved
                channel?.answer(saved)
                phase = .working("Signing in…")
                return
            }
            phase = .password(retry: retry)
        }
    }

    func submit(password: String, remember: Bool) {
        passwordToSave = remember ? password : nil
        typedPassword = password
        typedCode = nil
        alreadyResent = false
        channel?.answer(password)
        phase = .working("Signing in…")
    }

    func submit(code: String) {
        let digits = code.filter { !$0.isWhitespace }
        typedCode = digits
        alreadyResent = false
        channel?.answer(digits)
        phase = .working("Checking the code…")
    }

    func trustServer() {
        channel?.answer("yes")
        phase = .working("Contacting the university…")
    }

    // MARK: Progress

    private var signInSent: Bool {
        if case .working = phase { return askedPassword }
        return false
    }

    private func waitForTunnel(_ ssh: Process) {
        let port = self.port
        DispatchQueue.global().async { [weak self] in
            while ssh.isRunning {
                // Only trust an open port after signing in: before that it belongs to another program.
                if DispatchQueue.main.sync(execute: { self?.signInSent ?? false }), Port.isListening(port) {
                    DispatchQueue.main.async { self?.tunnelOpened(ssh) }
                    return
                }
                usleep(400_000)
            }
        }
    }

    private func tunnelOpened(_ ssh: Process) {
        guard process === ssh else { return }
        if let password = passwordToSave { Keychain.save(password, for: username) }
        forgetAnswers()
        skipSavedPassword = false
        channel?.close()
        channel = nil
        checkComputer()
    }

    func checkComputer() {
        guard let ssh = process else { return }
        phase = .working("Looking for your office computer…")
        let port = self.port
        DispatchQueue.global().async { [weak self] in
            let answers = Port.answersRDP(port) || Port.answersRDP(port)
            DispatchQueue.main.async {
                guard let self, self.process === ssh else { return }
                self.phase = .connected(computerAnswers: answers)
                if answers { self.openRemoteDesktop() }
            }
        }
    }

    private func ended(_ ssh: Process) {
        guard process === ssh else { return }   // ignored after Disconnect
        let wasConnected: Bool
        if case .connected = phase { wasConnected = true } else { wasConnected = false }
        process = nil
        channel?.close()
        channel = nil
        if case .working = phase, typedPassword != nil, !alreadyResent,
           Date().timeIntervalSince(startedAt) >= Self.signInLimit, Self.serverHungUp(errors) {
            alreadyResent = true
            start(resend: true)
            return
        }
        forgetAnswers()
        let failure = Self.explain(errors, wasConnected: wasConnected)
        if failure.title == "Sign-in wasn't accepted" && savedPasswordUsed { skipSavedPassword = true }
        phase = .failed(title: failure.title, detail: failure.detail)
    }

    static func serverHungUp(_ errors: String) -> Bool {
        ["Connection closed by", "Connection reset", "Broken pipe"].contains { errors.contains($0) }
            && !errors.contains("Permission denied")
    }

    static func explain(_ errors: String, wasConnected: Bool) -> (title: String, detail: String) {
        func has(_ parts: String...) -> Bool { parts.contains { errors.localizedCaseInsensitiveContains($0) } }
        if has("IDENTIFICATION HAS CHANGED") {
            return ("The server's identity changed",
                    "The university server isn't showing the key your Mac remembers. This can be routine maintenance, or someone intercepting the connection. Nothing was sent. Ask BIU support to confirm the change before removing the old key; the guide explains how.")
        }
        if wasConnected {
            return ("Connection lost", "The secure connection closed, usually because the Mac slept or changed networks. Connect again with a new code.")
        }
        if has("Permission denied", "Too many authentication failures") {
            return ("Sign-in wasn't accepted", "Check your BIU password, and use a fresh code from Authenticator.")
        }
        if has("Could not resolve", "timed out", "No route to host", "unreachable", "Connection refused") {
            return ("Can't reach the university", "Check your internet connection. This service only works from inside Israel.")
        }
        if serverHungUp(errors) {
            return ("The university closed the connection",
                    "This usually means the sign-in took too long. Have Authenticator open, then try again.")
        }
        if has("Address already in use", "cannot listen to port") {
            return ("Couldn't open the connection", "Another program took the port at the same moment. Try again.")
        }
        let last = errors.split(separator: "\n").last.map(String.init) ?? "The connection closed unexpectedly."
        return ("Couldn't connect", last)
    }

    // MARK: Remote desktop

    static func rdpFile(port: Int, username: String) -> String {
        ["full address:s:127.0.0.1:\(port)",
         "username:s:ccdom\\\(username)",
         "screen mode id:i:2",
         "dynamic resolution:i:1",
         "redirectclipboard:i:1"].joined(separator: "\r\n") + "\r\n"
    }

    static var windowsApp: URL? { NSWorkspace.shared.urlForApplication(withBundleIdentifier: windowsAppID) }

    func openRemoteDesktop() {
        #if TESTING
        return
        #else
        guard let app = Self.windowsApp else { return }
        do {
            let folder = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                     appropriateFor: nil, create: true)
                .appendingPathComponent("Office Connect", isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let file = folder.appendingPathComponent("Office computer.rdp")
            try Self.rdpFile(port: port, username: username).write(to: file, atomically: true, encoding: .utf8)
            NSWorkspace.shared.open([file], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
        } catch {
            NSAlert(error: error).runModal()
        }
        #endif
    }
}
