import SwiftUI

struct ContentView: View {
    @ObservedObject var connection: Connection
    @AppStorage("username") private var username = ""
    @AppStorage("computer") private var computer = ""
    @AppStorage("rememberPassword") private var remember = false
    @State private var password = ""
    @State private var code = ""
    @State private var forgot = false
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            content
        }
        .padding(24)
        .frame(width: 400, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var ready: Bool { Connection.isValidUser(username) && Connection.isValidAddress(computer) }

    private func start() {
        guard ready else { return }
        password = ""; code = ""; forgot = false
        connection.connect(user: username, computer: computer)
    }

    private func heading(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.title2.weight(.semibold))
            Text(detail).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func buttons(_ primary: String, enabled: Bool = true, cancel: String = "Cancel",
                         action: @escaping () -> Void) -> some View {
        HStack {
            Spacer()
            Button(cancel) { connection.disconnect() }.keyboardShortcut(.cancelAction)
            Button(primary, action: action).keyboardShortcut(.defaultAction).disabled(!enabled)
        }
        .controlSize(.large)
    }

    @ViewBuilder private var content: some View {
        switch connection.phase {
        case .idle:
            heading("Connect to your office computer", "You'll need your BIU password and a code from Microsoft Authenticator.")
            Form {
                TextField("BIU username", text: $username)
                TextField("Office computer IP", text: $computer)
            }
            .textFieldStyle(.roundedBorder)
            Text("Unofficial app. Not made or supported by Bar-Ilan University.")
                .font(.caption).foregroundStyle(.secondary)
            if Connection.windowsApp == nil {
                Link("Windows App is missing. Get it from the App Store",
                     destination: URL(string: "macappstore://apps.apple.com/app/id1295203466")!)
            }
            HStack {
                if remember {
                    Button(forgot ? "Password forgotten" : "Forget saved password") {
                        Keychain.delete(Connection.shortName(username)); remember = false; forgot = true
                    }
                    .buttonStyle(.link)
                }
                Spacer()
                Button("Connect", action: start).keyboardShortcut(.defaultAction).disabled(!ready)
            }
            .controlSize(.large)

        case .oldTunnel:
            heading("You're already connected another way",
                    "An earlier connection to the university is still open on this Mac. Closing it disconnects any remote desktop using it. Programs on your office computer keep running.")
            buttons("Close it and connect") { connection.closeOldTunnelAndConnect() }

        case .working(let message):
            HStack(spacing: 12) {
                ProgressView().controlSize(.small)
                Text(message)
                Spacer()
                Button("Cancel") { connection.disconnect() }.keyboardShortcut(.cancelAction)
            }

        case .password(let retry):
            heading("Enter your BIU password",
                    retry ? "That password or code wasn't accepted. Try again." : "The same one you use for university services.")
            SecureField("Password", text: $password)
                .textFieldStyle(.roundedBorder).focused($focused)
                .onAppear { password = ""; focused = true }
            Toggle("Remember it in my Mac's Keychain", isOn: $remember)
            buttons("Continue", enabled: !password.isEmpty) {
                connection.submit(password: password, remember: remember)
                password = ""
            }

        case .code(let retry):
            heading("Enter your Authenticator code",
                    retry ? "That code wasn't accepted. Wait for a new one and try again."
                          : "Open Microsoft Authenticator on your phone and choose mfa@esc.biu.ac.il.")
            TextField("Code", text: $code)
                .textFieldStyle(.roundedBorder).font(.title3.monospacedDigit()).focused($focused)
                .onAppear { code = ""; focused = true }
            buttons("Connect", enabled: !code.isEmpty) { connection.submit(code: code); code = "" }

        case .trust(let fingerprint):
            heading("Is this the right server?",
                    "Your Mac hasn't saved this server's key. Compare the fingerprint with one confirmed by BIU support before you trust it. Your password goes to this server.")
            Text(fingerprint).font(.callout.monospaced()).textSelection(.enabled)
            HStack {
                Spacer()
                Button("It matches, trust it") { connection.trustServer() }
                Button("Cancel") { connection.disconnect() }.keyboardShortcut(.defaultAction)
            }
            .controlSize(.large)

        case .connected(let answers):
            if answers {
                heading("Connected", "Your office computer opens in Windows App. Sign in there with your BIU password. Keep this app running while you work.")
                buttons("Open remote desktop", cancel: "Disconnect") { connection.openRemoteDesktop() }
            } else {
                heading("Your office computer isn't answering", "You're signed in to the university, but \(computer) didn't respond. It may be off or asleep, or its IP address may have changed.")
                buttons("Check again", cancel: "Disconnect") { connection.checkComputer() }
            }

        case .failed(let title, let detail):
            heading(title, detail)
            HStack {
                Link("BIU guide", destination: Connection.guide)
                Spacer()
                Button("Back") { connection.disconnect() }.keyboardShortcut(.cancelAction)
                Button("Try again", action: start).keyboardShortcut(.defaultAction).disabled(!ready)
            }
            .controlSize(.large)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    let connection = Connection()
    func applicationWillTerminate(_ notification: Notification) { connection.disconnect() }
    // Closing the window must not drop a live session.
    func applicationShouldTerminateAfterLastWindowClosed(_ app: NSApplication) -> Bool { !connection.isActive }
}

struct OfficeConnectApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    var body: some Scene {
        Window("BIU Remote Desktop Office Connect for Mac", id: "main") { ContentView(connection: delegate.connection) }
            .windowResizability(.contentSize)
    }
}
