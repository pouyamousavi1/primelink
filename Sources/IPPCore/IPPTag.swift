import Foundation

/// IPP delimiter tags (RFC 8010 §3.5.1). These separate attribute groups.
public enum IPPDelimiterTag: UInt8, Hashable, Sendable, CaseIterable {
    case operationAttributes   = 0x01
    case jobAttributes         = 0x02
    case endOfAttributes       = 0x03
    case printerAttributes     = 0x04
    case unsupportedAttributes = 0x05
}

/// IPP value tags (RFC 8010 §3.5.2).
///
/// The tag is retained on every decoded value rather than collapsed into a
/// Swift type, because `keyword`, `name` and `text` are all strings on the wire
/// but are not interchangeable to the printer — and because keeping it makes
/// re-encoding byte-exact, which is what lets the round-trip test prove the
/// codec.
public enum IPPValueTag: UInt8, Hashable, Sendable {
    case unsupported         = 0x10
    case unknown             = 0x12
    case noValue             = 0x13
    case notSettable         = 0x15
    case deleteAttribute     = 0x16
    case adminDefine         = 0x17

    case integer             = 0x21
    case boolean             = 0x22
    case enumValue           = 0x23

    case octetStringUnspecified = 0x30
    case dateTime            = 0x31
    case resolution          = 0x32
    case rangeOfInteger      = 0x33
    case begCollection       = 0x34
    case textWithLanguage    = 0x35
    case nameWithLanguage    = 0x36
    case endCollection       = 0x37

    case textWithoutLanguage = 0x41
    case nameWithoutLanguage = 0x42
    case keyword             = 0x44
    case uri                 = 0x45
    case uriScheme           = 0x46
    case charset             = 0x47
    case naturalLanguage     = 0x48
    case mimeMediaType       = 0x49
    case memberAttrName      = 0x4A

    /// True for tags whose payload is a plain UTF-8 string with no structure.
    public var isSimpleString: Bool {
        switch self {
        case .textWithoutLanguage, .nameWithoutLanguage, .keyword, .uri,
             .uriScheme, .charset, .naturalLanguage, .mimeMediaType, .memberAttrName:
            return true
        default:
            return false
        }
    }

    /// True for the out-of-band tags that carry no payload at all.
    public var isOutOfBand: Bool {
        switch self {
        case .unsupported, .unknown, .noValue, .notSettable, .deleteAttribute, .adminDefine:
            return true
        default:
            return false
        }
    }
}

/// IPP operation codes. Only the operations this printer advertises as
/// supported are listed.
public enum IPPOperation: UInt16, Hashable, Sendable {
    case printJob              = 0x0002
    case validateJob           = 0x0004
    case createJob             = 0x0005
    case sendDocument          = 0x0006
    case cancelJob             = 0x0008
    case getJobAttributes      = 0x0009
    case getJobs               = 0x000A
    case getPrinterAttributes  = 0x000B
    case holdJob               = 0x000C
    case releaseJob            = 0x000D
    case pausePrinter          = 0x0010
    case resumePrinter         = 0x0011
    case purgeJobs             = 0x0012
    case closeJob              = 0x003B
    case identifyPrinter       = 0x003C
}

/// IPP status codes.
///
/// Note that `successfulOkIgnoredOrSubstitutedAttributes` and
/// `successfulOkConflictingAttributes` are *success* codes that mean the device
/// silently altered the job. They must never be treated as a clean pass.
public struct IPPStatus: Hashable, Sendable, RawRepresentable {
    public var rawValue: UInt16
    public init(rawValue: UInt16) { self.rawValue = rawValue }

    public static let successfulOk                                  = IPPStatus(rawValue: 0x0000)
    public static let successfulOkIgnoredOrSubstitutedAttributes    = IPPStatus(rawValue: 0x0001)
    public static let successfulOkConflictingAttributes             = IPPStatus(rawValue: 0x0002)

    public static let clientErrorBadRequest                         = IPPStatus(rawValue: 0x0400)
    public static let clientErrorForbidden                          = IPPStatus(rawValue: 0x0401)
    public static let clientErrorNotAuthenticated                   = IPPStatus(rawValue: 0x0402)
    public static let clientErrorNotAuthorized                      = IPPStatus(rawValue: 0x0403)
    public static let clientErrorNotPossible                        = IPPStatus(rawValue: 0x0404)
    public static let clientErrorAttributesOrValuesNotSupported     = IPPStatus(rawValue: 0x040B)
    public static let clientErrorConflictingAttributes              = IPPStatus(rawValue: 0x040E)
    public static let serverErrorInternalError                      = IPPStatus(rawValue: 0x0500)
    public static let serverErrorDeviceError                        = IPPStatus(rawValue: 0x0503)
    public static let serverErrorTemporaryError                     = IPPStatus(rawValue: 0x0504)

    /// Any code below 0x0100 is a success per RFC 8011.
    public var isSuccess: Bool { rawValue < 0x0100 }

    /// True when the request succeeded but the device changed or dropped
    /// something. The caller must inspect `unsupported-attributes` and surface
    /// it rather than reporting a clean success.
    public var isSuccessWithChanges: Bool {
        self == .successfulOkIgnoredOrSubstitutedAttributes
            || self == .successfulOkConflictingAttributes
    }
}

extension IPPStatus: CustomStringConvertible {
    public var description: String {
        switch self {
        case .successfulOk:                               return "successful-ok"
        case .successfulOkIgnoredOrSubstitutedAttributes: return "successful-ok-ignored-or-substituted-attributes"
        case .successfulOkConflictingAttributes:          return "successful-ok-conflicting-attributes"
        case .clientErrorBadRequest:                      return "client-error-bad-request"
        case .clientErrorForbidden:                       return "client-error-forbidden"
        case .clientErrorNotAuthenticated:                return "client-error-not-authenticated"
        case .clientErrorNotAuthorized:                   return "client-error-not-authorized"
        case .clientErrorNotPossible:                     return "client-error-not-possible"
        case .clientErrorAttributesOrValuesNotSupported:  return "client-error-attributes-or-values-not-supported"
        case .clientErrorConflictingAttributes:           return "client-error-conflicting-attributes"
        case .serverErrorInternalError:                   return "server-error-internal-error"
        case .serverErrorDeviceError:                     return "server-error-device-error"
        case .serverErrorTemporaryError:                  return "server-error-temporary-error"
        default:
            return String(format: "0x%04x", rawValue)
        }
    }
}
