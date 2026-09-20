import Foundation

// Rendering, kept close to the model so both the CLI and any diagnostic output
// describe values identically.

extension IPPValue: CustomStringConvertible {
    public var description: String {
        switch content {
        case .integer(let v):
            return String(v)
        case .boolean(let v):
            return v ? "true" : "false"
        case .string(let s):
            return s
        case .withLanguage(let lang, let text):
            return "\(text) [\(lang)]"
        case .octets(let d):
            // Many vendor attributes are printable ASCII in an octetString.
            if let s = String(data: d, encoding: .utf8),
               s.allSatisfy({ !$0.isNewline && ($0.isASCII && !$0.unicodeScalars.contains { $0.value < 0x20 }) }) {
                return s
            }
            return "<\(d.count) octets>"
        case .dateTime(let d):
            return "<dateTime \(d.count) octets>"
        case .resolution(let cross, let feed, let units):
            return "\(cross)x\(feed)\(units == 3 ? "dpi" : units == 4 ? "dpcm" : "units\(units)")"
        case .range(let lower, let upper):
            return "\(lower)-\(upper)"
        case .collection(let members):
            let inner = members.map { "\($0.name)=\($0.valuesDescription)" }.joined(separator: " ")
            return "{\(inner)}"
        case .outOfBand:
            return tag == .noValue ? "no-value" : String(describing: tag)
        }
    }
}

extension IPPAttribute {
    public var valuesDescription: String {
        values.map(\.description).joined(separator: ",")
    }

    /// One line, in roughly the shape `ipptool -tv` prints.
    public var line: String {
        let tagName = values.first.map { String(describing: $0.tag) } ?? "?"
        let setOf = values.count > 1 ? "1setOf " : ""
        return "\(name) (\(setOf)\(tagName)) = \(valuesDescription)"
    }
}
