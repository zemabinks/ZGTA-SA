// SPDX-License-Identifier: AGPL-3.0-only
import Foundation

@main enum OriginalHandlingCheck {
    static func main() throws {
        let paths = CommandLine.arguments.dropFirst().map { URL(fileURLWithPath: $0) }
        guard paths.count == 2 else { throw NativeOriginalVehicleHandling.Failure.missingIdentifier }
        let source = try Data(contentsOf: paths[0])
        let input = try NativeOriginalVehicleHandling(table: source, identifier: "INFERNUS")
        let restored = try NativeOriginalVehicleHandling(row: input.row, identifier: "INFERNUS")
        guard let ref = try JSONSerialization.jsonObject(with: Data(contentsOf: paths[1])) as? [String: Any],
              let models = ref["models"] as? [String: Any], let car = models["411"] as? [String: Any],
              let reference = car["table"] as? [String: Any] else { throw NativeOriginalVehicleHandling.Failure.invalidTable }
        for (name, expected) in reference where name != "model" {
            if let n = expected as? NSNumber { precondition((restored.values[name] as? NSNumber)?.doubleValue == n.doubleValue, name) }
            else { precondition(restored.values[name] as? String == expected as? String, name) }
        }
        precondition(input.row == restored.row && restored.values["abs"] as? Bool == false && restored.values["electric"] as? Bool == false)
        let duplicate = Data((input.row + "\n" + input.row).utf8)
        do { _ = try NativeOriginalVehicleHandling(table: duplicate, identifier: "INFERNUS"); fatalError("Duplicate accepted") }
        catch NativeOriginalVehicleHandling.Failure.duplicateIdentifier { }
        var values = input.row.split(separator: " ").map(String.init)
        for (index, bad) in [(1, "NaN"), (11, "0"), (12, "1e309"), (31, "ZZZ"), (15, "Q")] {
            let old = values[index]; values[index] = bad; let line = values.joined(separator: " "); values[index] = old
            do { _ = try NativeOriginalVehicleHandling(row: line, identifier: "INFERNUS"); fatalError("Invalid car handling accepted") }
            catch NativeOriginalVehicleHandling.Failure.invalidRow { }
        }
        let flight = try NativeOriginalVehicleHandling.flightParameters(table: source, identifier: "RCRAIDER")
        guard let expectedFlight = (models["465"] as? [String: Any])?["flying"] as? NSDictionary else {
            fatalError("Expected original RC Raider flight reference")
        }
        precondition(expectedFlight.isEqual(to: flight))
        // Accept the original spelling only in the Raider's wind column.
        let original = String(decoding: source, as: UTF8.self).split(whereSeparator: \.isNewline).first {
            $0.split(whereSeparator: \.isWhitespace).prefix(2) == ["$", "RCRAIDER"]
        }!
        let fields = original.split(whereSeparator: \.isWhitespace).map(String.init)
        for (column, value, identifier) in [(15, "0.1x", "RCRAIDER"), (10, "0.1s", "RCRAIDER"), (1, "RCGOBLIN", "RCGOBLIN")] {
            var invalid = fields
            invalid[column] = value
            do {
                _ = try NativeOriginalVehicleHandling.flightParameters(table: Data(invalid.joined(separator: " ").utf8), identifier: identifier)
                fatalError("Accepted a malformed flight record")
            } catch NativeOriginalVehicleHandling.Failure.invalidRow {}
        }
        print("PASS", reference.count - 1, "independently prepared drivetrain, braking, traction, suspension and mass fields, plus original row persistence and rejection checks")
    }
}
