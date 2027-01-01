import AppKit
import SwiftUI

func runTests() {
    var failures = 0
    func check(_ ok: Bool, _ name: String) { print(ok ? "PASS" : "FAIL", name); if !ok { failures += 1 } }
    func wait(_ c: Connection, _ seconds: Double = 25, _ test: (Phase) -> Bool) -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end { if test(c.phase) { return true }; RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
        print("   stuck in", c.phase); return false
    }
    func snapshot(_ c: Connection, _ name: String) {
        guard let dir = ProcessInfo.processInfo.environment["SHOTS"] else { return }
        let view = NSHostingView(rootView: ContentView(connection: c).background(Color(nsColor: .windowBackgroundColor)))
        view.frame.size = view.fittingSize
        let window = NSWindow(contentRect: view.frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = view
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
        view.cacheDisplay(in: view.bounds, to: rep)
        try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(dir)/\(name).png"))
    }
    _ = NSApplication.shared
    Connection.tunnelGateway = "oc-test.invalid"   // never touch real tunnels
    UserDefaults.standard.register(defaults: ["username": "someone", "computer": "192.0.2.10"])
    func begin(_ mode: String) -> Connection {
        setenv("FAKE_MODE", mode, 1)
        let c = Connection(); c.connect(user: "test-user-oc@biu.ac.il", computer: "192.0.2.10"); return c
    }
    func signIn(_ c: Connection, remember: Bool = false) -> Bool {
        guard wait(c, 25, { $0 == .password(retry: false) }) else { return false }
        c.submit(password: "p@ss wörd", remember: remember)
        guard wait(c, 25, { $0 == .code(retry: false) }) else { return false }
        c.submit(code: "123 456"); return true
    }
    Keychain.delete("test-user-oc")

    if ProcessInfo.processInfo.environment["REAL"] != nil {
        unsetenv("TEST_SSH")
        let c = Connection()
        c.connect(user: ProcessInfo.processInfo.environment["REAL"]!, computer: "192.0.2.10")
        check(wait(c) { $0 == .password(retry: false) }, "real server reaches the password prompt")
        c.disconnect(); RunLoop.main.run(until: Date().addingTimeInterval(1))
        exit(failures == 0 ? 0 : 1)
    }

    check(Connection.isValidAddress("132.71.1.2") && !Connection.isValidAddress("1.2.3") && !Connection.isValidAddress("x y"), "address validation")
    check(Connection.isValidUser("abc1@biu.ac.il") && !Connection.isValidUser("-oProxy") && !Connection.isValidUser(""), "username validation")
    snapshot(Connection(), "1-start")

    let listing = """
      11 ssh -f -N -L 13389:132.71.1.2:3389 -l me -p 2222 gw.test
      12 /usr/bin/ssh -N -L 127.0.0.1:13390:132.71.1.2:3389 -l me gw.test
      13 ssh me@gw.test
      14 ssh -N -L 13389:10.0.0.1:3389 other.host
      15 grep ssh -L 13389:132.71.1.2:3389 gw.test
      16 ssh -N -L 8080:10.0.0.1:80 gw.test
    """
    check(OldTunnels.find(in: listing, gateway: "gw.test") == [11, 12], "only BIU remote desktop tunnels are matched")

    let decoy = Process()
    decoy.executableURL = URL(fileURLWithPath: "/bin/bash")
    decoy.arguments = ["-c", "exec -a ssh /usr/bin/perl -e 'sleep 60' -- -L 13389:192.0.2.10:3389 oc-test.invalid"]
    try! decoy.run(); usleep(500_000)
    var c = begin("ok")
    check(c.phase == .oldTunnel, "leftover tunnel is noticed"); snapshot(c, "8-old")
    check(decoy.isRunning, "and not closed without asking")
    c.closeOldTunnelAndConnect()
    check(wait(c) { $0 == .password(retry: false) } && !decoy.isRunning, "closing it continues to sign-in"); c.disconnect()

    c = begin("ok")
    check(wait(c) { $0 == .password(retry: false) }, "asks for password"); snapshot(c, "2-password")
    c.submit(password: "wrong", remember: true)
    check(wait(c) { $0 == .code(retry: false) }, "then asks for code"); snapshot(c, "3-code")
    c.submit(code: "000000")
    check(wait(c) { $0 == .password(retry: true) }, "wrong sign-in asks again")
    check(Keychain.password(for: "test-user-oc") == nil, "wrong password is not saved")
    c.submit(password: "p@ss wörd", remember: true)
    _ = wait(c) { $0 == .code(retry: true) }; c.submit(code: "123 456")
    check(wait(c) { $0 == .connected(computerAnswers: true) }, "connects and computer answers"); snapshot(c, "4-connected")
    check(Keychain.password(for: "test-user-oc") == "p@ss wörd", "good password is saved")
    let port = c.port; c.disconnect(); RunLoop.main.run(until: Date().addingTimeInterval(1))
    check(!Port.isListening(port), "disconnect closes the tunnel")

    c = begin("ok")
    check(wait(c) { $0 == .code(retry: false) }, "saved password skips to the code"); c.disconnect()
    Keychain.delete("test-user-oc")

    c = begin("trust")
    check(wait(c) { $0 == .trust(fingerprint: "SHA256:abc+/9") }, "unknown server shows fingerprint"); snapshot(c, "5-trust")
    c.trustServer(); check(wait(c) { $0 == .password(retry: false) }, "trusting continues"); c.disconnect()

    c = begin("changed")
    check(wait(c) { if case .failed("The server's identity changed", _) = $0 { return true }; return false }, "changed key is blocked"); snapshot(c, "6-changed")

    c = begin("silent"); _ = signIn(c)
    check(wait(c) { $0 == .connected(computerAnswers: false) }, "computer that is off is reported"); snapshot(c, "7-off"); c.disconnect()

    let log = NSTemporaryDirectory() + "oc-fake-\(getpid())"
    setenv("FAKE_LOG", log, 1)
    func connections() -> Int { ((try? Data(contentsOf: URL(fileURLWithPath: log))) ?? Data()).count }
    Connection.signInLimit = 0
    c = begin("slow-code"); _ = signIn(c)
    check(wait(c) { $0 == .connected(computerAnswers: true) } && connections() == 2, "timeout at the code recovers by itself"); c.disconnect()
    try? FileManager.default.removeItem(atPath: log)

    c = begin("slow-password"); _ = signIn(c)
    check(wait(c) { $0 == .connected(computerAnswers: true) } && connections() == 2, "timeout at the password recovers by itself"); c.disconnect()
    try? FileManager.default.removeItem(atPath: log)

    c = begin("slow-always"); _ = signIn(c)
    check(wait(c) { if case .failed("The university closed the connection", _) = $0 { return true }; return false } && connections() == 2,
          "repeated hang-ups stop after one retry")
    try? FileManager.default.removeItem(atPath: log)
    Connection.signInLimit = 30

    c = begin("drop"); _ = signIn(c); _ = wait(c) { $0 == .connected(computerAnswers: true) }
    check(wait(c) { if case .failed("Connection lost", _) = $0 { return true }; return false }, "dropped connection is reported")
    Keychain.delete("test-user-oc")
    print(failures == 0 ? "ALL PASSED" : "\(failures) FAILED"); exit(failures == 0 ? 0 : 1)
}
