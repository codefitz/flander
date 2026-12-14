import Foundation

@main
struct FileGuideCheck {
    static func main() async throws {
        let guide: FileGuide
        if let path = CommandLine.arguments.dropFirst().first {
            guide = try FileGuide.parse(Data(contentsOf: URL(fileURLWithPath: path)))
        } else {
            guide = try await FileGuide.download()
        }
        let home = FileManager.default.homeDirectoryForCurrentUser
        let history = home.appending(path: ".psql_history")
        precondition(guide.apps[".psql_history"] == "postgresql")
        precondition(guide.licence.contains("MIT License"))
        precondition(guide.tooltip(history, folder: false) == FileGuide.builtin.tooltip(history, folder: false))
        precondition(guide.tooltip(history, folder: false)!.contains("databases are unaffected"))
        precondition(guide.tooltip(home.appending(path: "Downloads/.psql_history"), folder: false) == nil)
        precondition(guide.tooltip(home.appending(path: ".zsh_sessions"), folder: true)!.contains("zsh"))
        precondition(guide.tooltip(home.appending(path: ".ssh"), folder: true)!.contains("lose access"))
        precondition((try? FileGuide.parse(Data())) == nil)
        print("Verified \(guide.apps.count) mappings and tooltip precedence")
    }
}
