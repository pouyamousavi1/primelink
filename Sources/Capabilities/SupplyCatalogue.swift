import Foundation

public struct SupplyPart: Hashable, Sendable {
    public let name: String
    public let partNumber: String
    public let yieldPages: Int

    public init(name: String, partNumber: String, yieldPages: Int) {
        self.name = name
        self.partNumber = partNumber
        self.yieldPages = yieldPages
    }
}

/// Xerox PC9SS-01U sold supplies identify replacements independently of serials.
public enum SupplyCatalogue {
    public static func part(for markerName: String) -> SupplyPart? {
        let name = markerName.split(separator: ";", maxSplits: 1).first.map(String.init)?.lowercased() ?? ""
        return parts.first { name.contains($0.0) }?.1
    }

    private static let parts: [(String, SupplyPart)] = [
        ("black toner", .init(name: "Black toner", partNumber: "006R01734", yieldPages: 30_000)),
        ("cyan toner", .init(name: "Cyan toner", partNumber: "006R01737", yieldPages: 34_000)),
        ("magenta toner", .init(name: "Magenta toner", partNumber: "006R01736", yieldPages: 32_000)),
        ("yellow toner", .init(name: "Yellow toner", partNumber: "006R01735", yieldPages: 34_000)),
        ("black drum", .init(name: "Black drum", partNumber: "013R00663", yieldPages: 190_000)),
        ("cyan drum", .init(name: "Colour drum", partNumber: "013R00664", yieldPages: 85_000)),
        ("magenta drum", .init(name: "Colour drum", partNumber: "013R00664", yieldPages: 85_000)),
        ("yellow drum", .init(name: "Colour drum", partNumber: "013R00664", yieldPages: 85_000)),
        ("corotron", .init(name: "Charge corotron", partNumber: "013R00650", yieldPages: 190_000)),
        ("fuser", .init(name: "Fuser (220 V)", partNumber: "008R13065", yieldPages: 200_000)),
        ("waste", .init(name: "Waste toner container", partNumber: "008R12990", yieldPages: 50_000)),
        ("feed roll", .init(name: "Feed roll", partNumber: "008R13169", yieldPages: 300_000)),
    ]
}
