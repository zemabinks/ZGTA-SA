// SPDX-License-Identifier: AGPL-3.0-only
import Foundation

@main struct TestZonePopulation {
    static func main() throws {
        guard CommandLine.arguments.count == 3 else { throw CocoaError(.fileReadUnknown) }
        let data = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))
        let reference = try JSONDecoder().decode([String:Int].self, from: Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[2])))
        let assignments = try NativeOriginalZoneInitialization.populationTypes(in: data)
        guard !assignments.isEmpty, assignments == reference else { throw NativeOriginalZoneInitialization.Failure("Desktop and iOS source assignments differ") }
        var truncated = data
        truncated.removeLast(truncated.count / 2)
        for bad in [truncated, Data(data.dropFirst()), Data(repeating: 0, count: 80)] {
            do {
                _ = try NativeOriginalZoneInitialization.populationTypes(in: bad)
            } catch is NativeOriginalZoneInitialization.Failure { continue }
            throw CocoaError(.fileReadCorruptFile)
        }
        print("PASS all \\(assignments.count) original literal zone population types matched the independent desktop converter; incomplete and malformed scripts rejected.")
    }
}
