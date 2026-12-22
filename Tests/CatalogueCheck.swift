import Foundation

@main
struct CatalogueCheck {
    static func main() async throws {
        let fm = FileManager.default
        let temp = fm.temporaryDirectory.appending(path: "Flander-casks-\(UUID())")
        let api = temp.appending(path: "api")
        try fm.createDirectory(at: api, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: temp) }
        let raw = Data(#"""
        [
          {"token":"alpha","name":["Alpha"],"artifacts":[{"zap":[
            {"trash":["~/.alpha","~/Library/Application Support/Alpha","~/.shared","~/.cache","~/.ssh","~/.alpha/*","~/../x","/Library/X","~/.env?","~/.foo/$PATH","~/.pgpass"]},
            {"script":{"executable":"ignored"}}
          ]}]},
          {"token":"beta","name":["Beta"],"artifacts":[{"zap":[{"trash":"~/.shared","delete":"~/.beta"}]}]}
        ]
        """#.utf8)
        let sample = try HomebrewCatalogue.parse(raw)
        precondition(sample.appCount == 2 && sample.paths.count == 4)
        precondition(sample.match(".alpha/sub/file.py")?.app == "Alpha")
        precondition(sample.match(".alpha-old") == nil && sample.match(".shared") == nil)
        let envelope = try JSONSerialization.data(withJSONObject: ["payload": String(decoding: raw, as: UTF8.self)])
        try envelope.write(to: api.appending(path: "cask.jws.json"))
        let local = HomebrewCatalogue.cached(newerThan: .distantPast, cache: temp)
        precondition(local?.local == true && local?.paths == sample.paths)
        precondition(HomebrewCatalogue.cached(newerThan: .distantFuture, cache: temp) == nil)
        let internalCache = Data(#"""
        {"casks":{"alpha":{"names":["Alpha"],"raw_artifacts":[["zap",{"trash":"/$HOME/.alpha"}]]}}}
        """#.utf8)
        let compact = try HomebrewCatalogue.parse(internalCache)
        precondition(compact.paths == [".alpha":"Alpha"])
        let saved = temp.appending(path: "saved.json")
        try sample.save(to: saved)
        for invalid in ["[]", "{}", "broken"] {
            do {
                try HomebrewCatalogue.parse(Data(invalid.utf8)).save(to: saved)
                fatalError("Accepted invalid update")
            } catch { precondition(HomebrewCatalogue.load(from: saved)?.paths == sample.paths) }
        }
        var guide = FileGuide(apps: [".beta":"Existing"], licence: "")
        guide.homebrew = sample
        let home = fm.homeDirectoryForCurrentUser
        func lookup(_ path: String) -> FileGuide.Finding? {
            guide.lookup(home.appending(path: path), folder: false)
        }
        precondition(lookup(".alpha/tools/mod.py")?.indicator == .unknown)
        precondition(lookup(".alpha/data.sqlite")?.indicator == .personal)
        precondition(lookup(".pgpass")?.indicator == .critical)
        precondition(lookup(".beta")?.purpose.contains("Existing") == true)
        precondition(lookup(".beta")?.source.contains("Homebrew") == true)
        guide.homebrew = nil
        precondition(lookup(".alpha/tools/mod.py") == nil)
        precondition(lookup(".beta")?.purpose.contains("Existing") == true)
        if let path = CommandLine.arguments.dropFirst().first {
            let real: HomebrewCatalogue
            if path == "--download" {
                real = try await HomebrewCatalogue.download()
            } else {
                real = try HomebrewCatalogue.parse(Data(contentsOf: URL(fileURLWithPath: path)))
            }
            try real.save(to: saved)
            precondition(HomebrewCatalogue.load(from: saved)?.paths == real.paths)
            print("Imported \(real.appCount) apps, \(real.paths.count) paths")
            print("X2Go:", real.match(".x2goclient/sessions")?.app ?? "not listed")
        }
        print("Catalogue checks passed")
    }
}
