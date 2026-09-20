import Foundation

public enum IPPEncodeError: Error, Hashable, Sendable, CustomStringConvertible {
    case valueTooLong(attribute: String, length: Int)
    case nameTooLong(attribute: String)
    case cannotEncodeOutOfBandWithPayload(attribute: String)

    public var description: String {
        switch self {
        case .valueTooLong(let a, let l):
            return "value for '\(a)' is \(l) octets; IPP allows at most 65535"
        case .nameTooLong(let a):
            return "attribute name '\(a)' exceeds 65535 octets"
        case .cannotEncodeOutOfBandWithPayload(let a):
            return "out-of-band value for '\(a)' unexpectedly carries a payload"
        }
    }
}

/// Writes the IPP binary encoding (RFC 8010).
///
/// Encoding a message produced by `IPPDecoder` reproduces the original bytes
/// exactly, which is what the round-trip test relies on.
public struct IPPEncoder {
    public init() {}

    public static func encode(_ message: IPPMessage) throws -> Data {
        var out = Data()
        out.append(message.versionMajor)
        out.append(message.versionMinor)
        out.appendBigEndian(message.code)
        out.appendBigEndian(message.requestID)

        for group in message.groups {
            out.append(group.tag.rawValue)
            for attribute in group.attributes {
                try encodeAttribute(attribute, into: &out)
            }
        }

        out.append(IPPDelimiterTag.endOfAttributes.rawValue)
        out.append(message.trailingData)
        return out
    }

    /// Writes one attribute. The first value carries the name; each subsequent
    /// value repeats the tag with a zero-length name, which is how IPP expresses
    /// a 1setOf.
    private static func encodeAttribute(_ attribute: IPPAttribute, into out: inout Data) throws {
        guard attribute.name.utf8.count <= 0xFFFF else {
            throw IPPEncodeError.nameTooLong(attribute: attribute.name)
        }
        for (index, value) in attribute.values.enumerated() {
            let name = index == 0 ? attribute.name : ""
            try encodeValue(value, name: name, attributeName: attribute.name, into: &out)
        }
    }

    private static func encodeValue(
        _ value: IPPValue,
        name: String,
        attributeName: String,
        into out: inout Data
    ) throws {
        out.append(value.tag.rawValue)
        let nameBytes = Array(name.utf8)
        out.appendBigEndian(UInt16(nameBytes.count))
        out.append(contentsOf: nameBytes)

        switch value.content {
        case .collection(let members):
            out.appendBigEndian(UInt16(0))            // begCollection carries no payload
            for member in members {
                // memberAttrName, then that member's values, all unnamed.
                let memberName = Array(member.name.utf8)
                out.append(IPPValueTag.memberAttrName.rawValue)
                out.appendBigEndian(UInt16(0))
                out.appendBigEndian(UInt16(memberName.count))
                out.append(contentsOf: memberName)

                for v in member.values {
                    try encodeValue(v, name: "", attributeName: member.name, into: &out)
                }
            }
            out.append(IPPValueTag.endCollection.rawValue)
            out.appendBigEndian(UInt16(0))            // name-length
            out.appendBigEndian(UInt16(0))            // value-length

        case .outOfBand:
            out.appendBigEndian(UInt16(0))

        case .integer(let v):
            out.appendBigEndian(UInt16(4))
            out.appendBigEndian(UInt32(bitPattern: v))

        case .boolean(let v):
            out.appendBigEndian(UInt16(1))
            out.append(v ? 1 : 0)

        case .range(let lower, let upper):
            out.appendBigEndian(UInt16(8))
            out.appendBigEndian(UInt32(bitPattern: lower))
            out.appendBigEndian(UInt32(bitPattern: upper))

        case .resolution(let cross, let feed, let units):
            out.appendBigEndian(UInt16(9))
            out.appendBigEndian(UInt32(bitPattern: cross))
            out.appendBigEndian(UInt32(bitPattern: feed))
            out.append(UInt8(bitPattern: units))

        case .string(let s):
            let bytes = Array(s.utf8)
            guard bytes.count <= 0xFFFF else {
                throw IPPEncodeError.valueTooLong(attribute: attributeName, length: bytes.count)
            }
            out.appendBigEndian(UInt16(bytes.count))
            out.append(contentsOf: bytes)

        case .octets(let d), .dateTime(let d):
            guard d.count <= 0xFFFF else {
                throw IPPEncodeError.valueTooLong(attribute: attributeName, length: d.count)
            }
            out.appendBigEndian(UInt16(d.count))
            out.append(d)

        case .withLanguage(let language, let text):
            let lang = Array(language.utf8)
            let txt = Array(text.utf8)
            let total = 2 + lang.count + 2 + txt.count
            guard total <= 0xFFFF else {
                throw IPPEncodeError.valueTooLong(attribute: attributeName, length: total)
            }
            out.appendBigEndian(UInt16(total))
            out.appendBigEndian(UInt16(lang.count))
            out.append(contentsOf: lang)
            out.appendBigEndian(UInt16(txt.count))
            out.append(contentsOf: txt)
        }
    }
}

extension Data {
    fileprivate mutating func appendBigEndian(_ v: UInt16) {
        append(UInt8(truncatingIfNeeded: v >> 8))
        append(UInt8(truncatingIfNeeded: v))
    }
    fileprivate mutating func appendBigEndian(_ v: UInt32) {
        append(UInt8(truncatingIfNeeded: v >> 24))
        append(UInt8(truncatingIfNeeded: v >> 16))
        append(UInt8(truncatingIfNeeded: v >> 8))
        append(UInt8(truncatingIfNeeded: v))
    }
}
