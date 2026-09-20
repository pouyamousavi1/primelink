import Foundation

/// A single IPP attribute value, paired with the wire tag it arrived under.
public struct IPPValue: Hashable, Sendable {
    public var tag: IPPValueTag
    public var content: Content

    public init(tag: IPPValueTag, content: Content) {
        self.tag = tag
        self.content = content
    }

    public enum Content: Hashable, Sendable {
        case integer(Int32)
        case boolean(Bool)
        case string(String)
        case octets(Data)
        case dateTime(Data)                                  // 11 octets, RFC 2579
        case resolution(cross: Int32, feed: Int32, units: Int8)
        case range(lower: Int32, upper: Int32)
        case collection([IPPAttribute])
        case withLanguage(language: String, text: String)
        case outOfBand                                        // unknown / no-value / unsupported
    }
}

// Convenience constructors, so building a job reads like the IPP spec.
extension IPPValue {
    public static func integer(_ v: Int) -> IPPValue {
        IPPValue(tag: .integer, content: .integer(Int32(v)))
    }
    public static func enumValue(_ v: Int) -> IPPValue {
        IPPValue(tag: .enumValue, content: .integer(Int32(v)))
    }
    public static func boolean(_ v: Bool) -> IPPValue {
        IPPValue(tag: .boolean, content: .boolean(v))
    }
    public static func keyword(_ v: String) -> IPPValue {
        IPPValue(tag: .keyword, content: .string(v))
    }
    public static func name(_ v: String) -> IPPValue {
        IPPValue(tag: .nameWithoutLanguage, content: .string(v))
    }
    public static func text(_ v: String) -> IPPValue {
        IPPValue(tag: .textWithoutLanguage, content: .string(v))
    }
    public static func uri(_ v: String) -> IPPValue {
        IPPValue(tag: .uri, content: .string(v))
    }
    public static func charset(_ v: String) -> IPPValue {
        IPPValue(tag: .charset, content: .string(v))
    }
    public static func naturalLanguage(_ v: String) -> IPPValue {
        IPPValue(tag: .naturalLanguage, content: .string(v))
    }
    public static func mimeMediaType(_ v: String) -> IPPValue {
        IPPValue(tag: .mimeMediaType, content: .string(v))
    }
    public static func resolution(cross: Int, feed: Int, units: Int8 = 3) -> IPPValue {
        IPPValue(tag: .resolution,
                 content: .resolution(cross: Int32(cross), feed: Int32(feed), units: units))
    }
    public static func collection(_ attributes: [IPPAttribute]) -> IPPValue {
        IPPValue(tag: .begCollection, content: .collection(attributes))
    }
}

// Typed readers. Each returns nil rather than trapping, so a device that sends
// something unexpected produces a diagnosable miss instead of a crash.
extension IPPValue {
    public var intValue: Int? {
        if case .integer(let v) = content { return Int(v) }
        return nil
    }
    public var boolValue: Bool? {
        if case .boolean(let v) = content { return v }
        return nil
    }
    public var stringValue: String? {
        switch content {
        case .string(let s): return s
        case .withLanguage(_, let s): return s
        default: return nil
        }
    }
    public var collectionValue: [IPPAttribute]? {
        if case .collection(let a) = content { return a }
        return nil
    }
    public var rangeValue: (lower: Int, upper: Int)? {
        if case .range(let l, let u) = content { return (Int(l), Int(u)) }
        return nil
    }
    public var resolutionValue: (cross: Int, feed: Int, units: Int8)? {
        if case .resolution(let c, let f, let u) = content { return (Int(c), Int(f), u) }
        return nil
    }
}

/// A named IPP attribute and its one-or-more values.
public struct IPPAttribute: Hashable, Sendable {
    public var name: String
    public var values: [IPPValue]

    public init(name: String, values: [IPPValue]) {
        self.name = name
        self.values = values
    }
    public init(name: String, value: IPPValue) {
        self.init(name: name, values: [value])
    }

    public var first: IPPValue? { values.first }

    // Shorthands used heavily by Capabilities.
    public var asInt: Int? { values.first?.intValue }
    public var asBool: Bool? { values.first?.boolValue }
    public var asString: String? { values.first?.stringValue }
    public var asStrings: [String] { values.compactMap(\.stringValue) }
    public var asInts: [Int] { values.compactMap(\.intValue) }
    public var asCollections: [[IPPAttribute]] { values.compactMap(\.collectionValue) }

    /// Looks up a member of a collection value by name.
    public func member(_ name: String) -> IPPAttribute? {
        values.first?.collectionValue?.first { $0.name == name }
    }
}

/// One delimited group of attributes within an IPP message.
public struct IPPAttributeGroup: Hashable, Sendable {
    public var tag: IPPDelimiterTag
    public var attributes: [IPPAttribute]

    public init(tag: IPPDelimiterTag, attributes: [IPPAttribute] = []) {
        self.tag = tag
        self.attributes = attributes
    }

    public subscript(name: String) -> IPPAttribute? {
        attributes.first { $0.name == name }
    }
}

/// A decoded or to-be-encoded IPP message.
///
/// `code` is the operation id on a request and the status code on a response;
/// the wire format uses the same two octets for both.
public struct IPPMessage: Hashable, Sendable {
    public var versionMajor: UInt8
    public var versionMinor: UInt8
    public var code: UInt16
    public var requestID: UInt32
    public var groups: [IPPAttributeGroup]
    /// Anything after the end-of-attributes tag — the document data on a
    /// Print-Job request. Usually empty for responses.
    public var trailingData: Data

    public init(
        versionMajor: UInt8 = 2,
        versionMinor: UInt8 = 0,
        code: UInt16,
        requestID: UInt32 = 1,
        groups: [IPPAttributeGroup] = [],
        trailingData: Data = Data()
    ) {
        self.versionMajor = versionMajor
        self.versionMinor = versionMinor
        self.code = code
        self.requestID = requestID
        self.groups = groups
        self.trailingData = trailingData
    }

    public var status: IPPStatus { IPPStatus(rawValue: code) }
    public var operation: IPPOperation? { IPPOperation(rawValue: code) }

    public func group(_ tag: IPPDelimiterTag) -> IPPAttributeGroup? {
        groups.first { $0.tag == tag }
    }

    /// Printer attributes from a Get-Printer-Attributes response.
    public var printerAttributes: IPPAttributeGroup? { group(.printerAttributes) }
    /// Job attributes from a Print-Job / Get-Job-Attributes response.
    public var jobAttributes: IPPAttributeGroup? { group(.jobAttributes) }
    /// Attributes the device rejected or substituted. Non-empty means trouble
    /// even when the status code says success.
    public var unsupportedAttributes: [IPPAttribute] {
        group(.unsupportedAttributes)?.attributes ?? []
    }

    /// Convenience lookup across every group.
    public subscript(name: String) -> IPPAttribute? {
        for g in groups {
            if let a = g[name] { return a }
        }
        return nil
    }
}
