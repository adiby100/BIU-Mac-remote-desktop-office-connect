import Foundation

if let directory = ProcessInfo.processInfo.environment[Askpass.envKey] {
    Askpass.run(directory: directory, prompt: CommandLine.arguments.dropFirst().first ?? "")
}
#if TESTING
runTests()
#else
OfficeConnectApp.main()
#endif
