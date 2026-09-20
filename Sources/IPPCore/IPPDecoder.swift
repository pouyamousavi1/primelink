import Foundation

public enum IPPDecodeError: Error, Hashable, Sendable, CustomStringConvertible {
    case truncated(offset: Int, needed: Int, available: Int)
    case unknownValueTag(UInt8, offset: Int)
    case additionalValueWithoutAttribute(offset: Int)
    case attributeOutsideGroup(offset: Int)
    case badLength(tag: UInt8, expected: Int, got: Int, offset: Int)
    case unterminatedCollection(offset: Int)
    case invalidUTF8(offset: Int)

    public var description: String {
        switch self {
        case .truncated(let o, let n, let a):
            return "truncated at offset \(o): needed \(n) bytes, \(a) available"
        case .unknownValueTag(let t, let o):
            return String(format: "unknown value tag 0x%02x at offset %d", t, o)
        case .additionalValueWithoutAttribute(let o):
            return "zero-length attribute name at offset \(o) with no preceding attribute"
        case .attributeOutsideGroup(let o):
            return "attribute at offset \(o) before any delimiter tag"
        case .badLength(let t, let e, let g, let o):
            return String(format: "tag 0x%02x at offset %d: expected %d-octet value, got %d", t, o, e, g)
        case .unterminatedCollection(let o):
            return "collection beginning near offset \(o) was never closed"
        case .invalidUTF8(let o):
            return "value at offset \(o) is not valid UTF-8"
        }
    }
}

/// Reads the IPP binary encoding (RFC 8010).
public struct IPPDecoder {
    private let bytes: [UInt8]
    private var offset: Int = 0

    public init(_ data: Data) { self.bytes = [UInt8](data) }

    public static func decode(_ data: Data) throws -> IPPMessage {
        var d = IPPDecoder(data)
        return try d.decodeMessage()
    }

    // MARK: - Primitive reads

    private mutating func byte() throws -> UInt8 {
        guard offset < bytes.count else {
            throw IPPDecodeError.truncated(offset: offset, needed: 1, available: 0)
        }
        defer { offset += 1 }
        return bytes[offset]
    }

    private mutating func uint16() throws -> UInt16 {
        guard offset + 2 <= bytes.count else {
            throw IPPDecodeError.truncated(offset: offset, needed: 2, available: bytes.count - offset)
        }
        defer { offset += 2 }
        return UInt16(bytes[offset]) << 8 | UInt16(bytes[offset + 1])
    }

    private mutating func uint32() throws -> UInt32 {
        guard offset + 4 <= bytes.count else {
            throw IPPDecodeError.truncated(offset: offset, needed: 4, available: bytes.count - offset)
        }
        defer { offset += 4 }
        return UInt32(bytes[offset]) << 24 | UInt32(bytes[offset + 1]) << 16
             | UInt32(bytes[offset + 2]) << 8 | UInt32(bytes[offset + 3])
    }

    private mutating func take(_ n: Int) throws -> [UInt8] {
        guard n >= 0, offset + n <= bytes.count else {
            throw IPPDecodeError.truncated(offset: offset, needed: n, available: bytes.count - offset)
        }
        defer { offset += n }
        return Array(bytes[offset ..< offset + n])
    }

    private func utf8(_ raw: [UInt8], at o: Int) throws -> String {
        guard let s = String(bytes: raw, encoding: .utf8) else {
            throw IPPDecodeError.invalidUTF8(offset: o)
        }
        return s
    }

    private static func int32(_ raw: [UInt8]) -> Int32 {
        var v: UInt32 = 0
        for b in raw { v = v << 8 | UInt32(b) }
        return Int32(bitPattern: v)
    }

    // MARK: - Message

    public mutating func decodeMessage() throws -> IPPMessage {
        let major = try byte()
        let minor = try byte()
        let code = try uint16()
        let reqID = try uint32()

        var groups: [IPPAttributeGroup] = []
        var sawEnd = false

        loop: while offset < bytes.count {
            let tagByte = try byte()

            if let delim = IPPDelimiterTag(rawValue: tagByte) {
                if delim == .endOfAttributes { sawEnd = true; break loop }
                groups.append(IPPAttributeGroup(tag: delim))
                continue
            }

            guard let tag = IPPValueTag(rawValue: tagByte) else {
                throw IPPDecodeError.unknownValueTag(tagByte, offset: offset - 1)
            }
            guard !groups.isEmpty else {
                throw IPPDecodeError.attributeOutsideGroup(offset: offset - 1)
            }

            let nameLength = Int(try uint16())
            let nameStart = offset
            let nameRaw = try take(nameLength)
            let name = try utf8(nameRaw, at: nameStart)

            // begCollection opens a nested structure rather than carrying a
            // plain payload, so it is read separately.
            let value: IPPValue
            if tag == .begCollection {
                _ = try uint16()                     // value-length, always 0 here
                let members = try decodeCollectionBody()
                value = IPPValue(tag: .begCollection, content: .collection(members))
            } else {
                value = try decodeSimpleValue(tag: tag)
            }

            if nameLength == 0 {
                // Normally an additional value for the attribute just decoded.
                //
                // But a group can legitimately *open* with one: this printer
                // answers an unsupported `overrides` set with a bare
                // out-of-band marker — tag 0x10, zero-length name, zero-length
                // value — as the only entry in its unsupported-attributes
                // group. RFC 8010 does not describe that shape, and refusing to
                // parse it would turn a readable "I ignored something" reply
                // into an unreadable failure. It is kept as a nameless
                // attribute so the caller still sees that something was
                // rejected.
                if var last = groups[groups.count - 1].attributes.popLast() {
                    last.values.append(value)
                    groups[groups.count - 1].attributes.append(last)
                } else {
                    groups[groups.count - 1].attributes
                        .append(IPPAttribute(name: "", value: value))
                }
            } else {
                groups[groups.count - 1].attributes
                    .append(IPPAttribute(name: name, value: value))
            }
        }

        let trailing: Data
        if sawEnd, offset < bytes.count {
            trailing = Data(bytes[offset...])
        } else {
            trailing = Data()
        }

        return IPPMessage(
            versionMajor: major, versionMinor: minor,
            code: code, requestID: reqID,
            groups: groups, trailingData: trailing
        )
    }

    /// Decodes everything up to the matching `endCollection`.
    ///
    /// Inside a collection every entry has a zero-length name. A `memberAttrName`
    /// entry starts a new member; any other value tag appends an additional
    /// value to the member in progress. That distinction is the only way to tell
    /// "next member" from "another value of this member".
    private mutating func decodeCollectionBody() throws -> [IPPAttribute] {
        var members: [IPPAttribute] = []
        var pendingName: String? = nil
        let start = offset

        while offset < bytes.count {
            let tagByte = try byte()
            guard let tag = IPPValueTag(rawValue: tagByte) else {
                throw IPPDecodeError.unknownValueTag(tagByte, offset: offset - 1)
            }

            if tag == .endCollection {
                _ = try uint16()   // name-length, 0
                _ = try uint16()   // value-length, 0
                return members
            }

            _ = try uint16()       // name-length inside a collection is always 0

            switch tag {
            case .memberAttrName:
                let len = Int(try uint16())
                let o = offset
                pendingName = try utf8(try take(len), at: o)

            case .begCollection:
                _ = try uint16()   // value-length, 0
                let nested = try decodeCollectionBody()
                let v = IPPValue(tag: .begCollection, content: .collection(nested))
                try append(v, toMemberNamed: &pendingName, in: &members)

            default:
                let v = try decodeSimpleValue(tag: tag)
                try append(v, toMemberNamed: &pendingName, in: &members)
            }
        }
        throw IPPDecodeError.unterminatedCollection(offset: start)
    }

    private func append(
        _ value: IPPValue,
        toMemberNamed pendingName: inout String?,
        in members: inout [IPPAttribute]
    ) throws {
        if let n = pendingName {
            members.append(IPPAttribute(name: n, value: value))
            pendingName = nil
        } else {
            guard var last = members.popLast() else {
                throw IPPDecodeError.additionalValueWithoutAttribute(offset: offset)
            }
            last.values.append(value)
            members.append(last)
        }
    }

    private mutating func decodeSimpleValue(tag: IPPValueTag) throws -> IPPValue {
        let length = Int(try uint16())
        let valueOffset = offset
        let raw = try take(length)

        if tag.isOutOfBand {
            return IPPValue(tag: tag, content: .outOfBand)
        }

        switch tag {
        case .integer, .enumValue:
            guard length == 4 else {
                throw IPPDecodeError.badLength(tag: tag.rawValue, expected: 4, got: length, offset: valueOffset)
            }
            return IPPValue(tag: tag, content: .integer(Self.int32(raw)))

        case .boolean:
            guard length == 1 else {
                throw IPPDecodeError.badLength(tag: tag.rawValue, expected: 1, got: length, offset: valueOffset)
            }
            return IPPValue(tag: tag, content: .boolean(raw[0] != 0))

        case .rangeOfInteger:
            guard length == 8 else {
                throw IPPDecodeError.badLength(tag: tag.rawValue, expected: 8, got: length, offset: valueOffset)
            }
            return IPPValue(tag: tag, content: .range(
                lower: Self.int32(Array(raw[0..<4])),
                upper: Self.int32(Array(raw[4..<8]))
            ))

        case .resolution:
            guard length == 9 else {
                throw IPPDecodeError.badLength(tag: tag.rawValue, expected: 9, got: length, offset: valueOffset)
            }
            return IPPValue(tag: tag, content: .resolution(
                cross: Self.int32(Array(raw[0..<4])),
                feed: Self.int32(Array(raw[4..<8])),
                units: Int8(bitPattern: raw[8])
            ))

        case .dateTime:
            return IPPValue(tag: tag, content: .dateTime(Data(raw)))

        case .textWithLanguage, .nameWithLanguage:
            // Two counted strings: language then text.
            guard length >= 4 else {
                throw IPPDecodeError.badLength(tag: tag.rawValue, expected: 4, got: length, offset: valueOffset)
            }
            let langLen = Int(UInt16(raw[0]) << 8 | UInt16(raw[1]))
            guard 2 + langLen + 2 <= length else {
                throw IPPDecodeError.badLength(tag: tag.rawValue, expected: 2 + langLen + 2, got: length, offset: valueOffset)
            }
            let lang = try utf8(Array(raw[2 ..< 2 + langLen]), at: valueOffset)
            let textLenAt = 2 + langLen
            let textLen = Int(UInt16(raw[textLenAt]) << 8 | UInt16(raw[textLenAt + 1]))
            let textStart = textLenAt + 2
            guard textStart + textLen <= length else {
                throw IPPDecodeError.badLength(tag: tag.rawValue, expected: textStart + textLen, got: length, offset: valueOffset)
            }
            let text = try utf8(Array(raw[textStart ..< textStart + textLen]), at: valueOffset)
            return IPPValue(tag: tag, content: .withLanguage(language: lang, text: text))

        case .octetStringUnspecified:
            return IPPValue(tag: tag, content: .octets(Data(raw)))

        default:
            if tag.isSimpleString {
                return IPPValue(tag: tag, content: .string(try utf8(raw, at: valueOffset)))
            }
            // Anything else is preserved verbatim rather than guessed at.
            return IPPValue(tag: tag, content: .octets(Data(raw)))
        }
    }
}
