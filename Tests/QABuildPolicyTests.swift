import Foundation

@MainActor enum QABuildPolicyTests {
    static func run() throws {
        func plan(_ mode: String) throws -> [String: String] {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
            process.arguments = ["Scripts/qa-build-policy.py", mode]
            let pipe = Pipe(); process.standardOutput = pipe
            try process.run(); let data = pipe.fileHandleForReading.readDataToEndOfFile(); process.waitUntilExit()
            assert(process.terminationStatus == 0)
            return try JSONDecoder().decode([String: String].self, from: data)
        }
        let first = try plan("--qa")
        for alias in ["--hub-qa", "--tabs-qa"] { let aliasPlan = try plan(alias); assert(aliasPlan == first) }
        assert(first["display_name"] == "Tempo Widget QA" && first["bundle_id"] != "local.tempo.today")
        assert(first["destination"]?.hasSuffix("Tempo Managed QA.noindex/Tempo Widget QA.app") == true)
        assert(first["storage_name"] != "Tempo" && first["group_suffix"] != "tempo.widgets")
        let second = try plan("--qa")
        assert(first == second, "Repeated builds must reuse the same identity and destination")
        let experiment = try plan("--tabs-experiment"), release = try plan("--release")
        assert(experiment["bundle_id"] != first["bundle_id"] && experiment["destination"] != first["destination"])
        assert(release["destination"] == "" && release["display_name"] == "Tempo", "Production is packaging only; no automatic installation")
        print("PASS: QA build aliases reuse one managed identity, explicit experiment separation and production no-install policy")
    }
}
