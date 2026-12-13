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
        let releaseQA = try plan("--release-qa")
        assert(release["configuration"] == "Release" && releaseQA["configuration"] == "Release")
        assert(first["configuration"] == "Debug")
        assert(release["flags"] == "WIDGET_INLINE_ACTIONS", "Production includes inline actions without any QA flags")
        assert(releaseQA.filter { $0.key != "configuration" } == first.filter { $0.key != "configuration" },
               "Release QA must reuse the same isolated identity, data and App Group")
        assert(experiment["flags"]?.contains("WIDGET_INLINE_ACTIONS") == false)
        print("PASS: release inline actions, isolated Release QA, managed identity reuse and production no-install policy")
    }
}
