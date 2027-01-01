import Foundation
import Security

// MARK: - Helper mode
// ssh runs this same executable whenever it needs an answer (password, code, host key).
// The helper hands the question to the app over a private pipe and prints the reply for ssh.

enum Askpass {
    static let envKey = "OFFICE_CONNECT_IPC"

    static func run(directory: String, prompt: String) -> Never {
        let reply = open(directory + "/reply", O_RDONLY)
        let request = open(directory + "/request", O_WRONLY | O_NONBLOCK)
        guard reply >= 0, request >= 0 else { exit(1) }
        let question = Array(prompt.utf8) + [0]
        guard write(request, question, question.count) == question.count else { exit(1) }

        var answer: [UInt8] = []
        var byte: UInt8 = 0
        while read(reply, &byte, 1) == 1, byte != 10 { answer.append(byte) }
        guard answer.first == UInt8(ascii: "+") else { exit(1) }
        let output = Array(answer.dropFirst()) + [10]
        _ = write(STDOUT_FILENO, output, output.count)
        exit(0)
    }
}

/// The app's end of the pipe.
final class PromptChannel {
    let directory: String
    private let request: Int32
    private let reply: Int32
    private var source: DispatchSourceRead?
    private var buffer: [UInt8] = []

    init?(onPrompt: @escaping (String) -> Void) {
        var template = Array((NSTemporaryDirectory() + "officeconnect.XXXXXX").utf8CString)
        // Read the result while the buffer is still pinned; the pointer isn't valid afterwards.
        let made = template.withUnsafeMutableBufferPointer { buffer in
            mkdtemp(buffer.baseAddress!).map { String(cString: $0) }   // mode 0700
        }
        guard let made else { return nil }
        directory = made
        mkfifo(directory + "/request", 0o600)
        mkfifo(directory + "/reply", 0o600)
        request = open(directory + "/request", O_RDWR | O_NONBLOCK | O_CLOEXEC)
        reply = open(directory + "/reply", O_RDWR | O_NONBLOCK | O_CLOEXEC)
        guard request >= 0, reply >= 0 else { return nil }

        let (req, rep) = (request, reply)
        let src = DispatchSource.makeReadSource(fileDescriptor: req, queue: .main)
        src.setEventHandler { [weak self] in
            guard let self else { return }
            var chunk = [UInt8](repeating: 0, count: 4096)
            let n = read(req, &chunk, chunk.count)
            if n > 0 { self.buffer += chunk[0..<n] }
            while let end = self.buffer.firstIndex(of: 0) {
                let text = String(decoding: self.buffer[..<end], as: UTF8.self)
                self.buffer.removeSubrange(...end)
                onPrompt(text)
            }
        }
        src.setCancelHandler { Darwin.close(req); Darwin.close(rep) }
        src.resume()
        source = src
    }

    func answer(_ text: String) { send("+" + text + "\n") }
    func refuse() { send("-\n") }

    private func send(_ text: String) {
        let bytes = Array(text.utf8)
        _ = write(reply, bytes, bytes.count)
    }

    func close() {
        source?.cancel()
        source = nil
        try? FileManager.default.removeItem(atPath: directory)
    }
}

// MARK: - Keychain

enum Keychain {
    #if TESTING
    private static let service = "Office Connect Tests"   // tests must never see a real password
    #else
    private static let service = "Office Connect"
    #endif

    private static func query(_ account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }

    static func password(for account: String) -> String? {
        var q = query(account)
        q[kSecReturnData as String] = true
        var item: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    @discardableResult
    static func save(_ password: String, for account: String) -> Bool {
        delete(account)
        var q = query(account)
        q[kSecValueData as String] = Data(password.utf8)
        q[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlocked
        return SecItemAdd(q as CFDictionary, nil) == errSecSuccess
    }

    static func delete(_ account: String) { SecItemDelete(query(account) as CFDictionary) }
}

// MARK: - Leftover tunnels

enum OldTunnels {
    /// Picks out remote desktop tunnels through `gateway` from `ps` output. Other ssh sessions are ignored.
    static func find(in listing: String, gateway: String) -> [pid_t] {
        listing.split(separator: "\n").compactMap { line in
            let words = line.split(separator: " ").map(String.init)
            guard words.count > 2, let pid = pid_t(words[0]),
                  words[1] == "ssh" || words[1].hasSuffix("/ssh"),
                  words.contains(where: { $0 == gateway || $0.hasSuffix("@" + gateway) }),
                  words.contains(where: {
                      $0.range(of: "^(-L)?([0-9a-z.]+:)?[0-9]+:[0-9.]+:3389$", options: .regularExpression) != nil
                  })
            else { return nil }
            return pid
        }
    }

    static func running(gateway: String) -> [pid_t] {
        let ps = Process()
        ps.executableURL = URL(fileURLWithPath: "/bin/ps")
        ps.arguments = ["-xww", "-o", "pid=,command="]   // only this user's processes
        let pipe = Pipe()
        ps.standardOutput = pipe
        guard (try? ps.run()) != nil else { return [] }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        ps.waitUntilExit()
        return find(in: String(decoding: data, as: UTF8.self), gateway: gateway)
    }

    /// Asks them to stop and waits up to three seconds. Returns whether they're all gone.
    static func close(gateway: String) -> Bool {
        running(gateway: gateway).forEach { kill($0, SIGTERM) }
        for _ in 0..<15 {
            if running(gateway: gateway).isEmpty { return true }
            usleep(200_000)
        }
        return false
    }
}

// MARK: - Local port checks

enum Port {
    private static func connect(_ port: Int, timeout: Int) -> Int32? {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { return nil }
        var on: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
        var limit = timeval(tv_sec: timeout, tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &limit, socklen_t(MemoryLayout<timeval>.size))
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = in_port_t(port).bigEndian
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        let result = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        if result != 0 { Darwin.close(fd); return nil }
        return fd
    }

    static func isListening(_ port: Int) -> Bool {
        guard let fd = connect(port, timeout: 1) else { return false }
        Darwin.close(fd)
        return true
    }

    static func firstFree(from start: Int) -> Int? {
        (start..<(start + 20)).first { !isListening($0) }
    }

    /// Sends the opening packet of an RDP session and checks that an RDP server answers.
    static func answersRDP(_ port: Int) -> Bool {
        guard let fd = connect(port, timeout: 10) else { return false }
        defer { Darwin.close(fd) }
        let hello: [UInt8] = [3, 0, 0, 19, 14, 0xE0, 0, 0, 0, 0, 0, 1, 0, 8, 0, 3, 0, 0, 0]
        guard send(fd, hello, hello.count, 0) == hello.count else { return false }
        var first: UInt8 = 0
        return recv(fd, &first, 1, 0) == 1 && first == 3
    }
}
