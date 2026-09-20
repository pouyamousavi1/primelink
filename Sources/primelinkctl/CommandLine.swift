import Foundation

/// A deliberately small argument parser. The CLI is this project's test
/// harness, so it must not depend on anything fetched over the network.
struct Args {
    let command: String
    private let flags: [String: String]
    private let positional: [String]
    private let present: Set<String>

    init(_ argv: [String]) {
        var rest = Array(argv.dropFirst())
        command = rest.first ?? "help"
        if !rest.isEmpty { rest.removeFirst() }

        var flags: [String: String] = [:]
        var positional: [String] = []
        var present: Set<String> = []
        var i = 0
        while i < rest.count {
            let token = rest[i]
            if token.hasPrefix("--") {
                let key = String(token.dropFirst(2))
                present.insert(key)
                if i + 1 < rest.count, !rest[i + 1].hasPrefix("--") {
                    flags[key] = rest[i + 1]
                    i += 2
                    continue
                }
            } else {
                positional.append(token)
            }
            i += 1
        }
        self.flags = flags
        self.positional = positional
        self.present = present
    }

    func string(_ name: String, default def: String) -> String { flags[name] ?? def }
    func string(_ name: String) -> String? { flags[name] }
    func int(_ name: String) -> Int? { flags[name].flatMap(Int.init) }
    func has(_ name: String) -> Bool { present.contains(name) }
    func arg(_ index: Int) -> String? {
        index < positional.count ? positional[index] : nil
    }
}

enum Term {
    static func out(_ s: String) { print(s) }
    static func err(_ s: String) { FileHandle.standardError.write(Data((s + "\n").utf8)) }
    static func heading(_ s: String) { print("\n\(s)\n" + String(repeating: "-", count: s.count)) }
    static func fail(_ s: String) -> Never {
        err("error: \(s)")
        exit(1)
    }
}

extension String {
    /// Left-justifies to `width`, for aligned table output.
    func pad(_ width: Int) -> String {
        count >= width ? self : self + String(repeating: " ", count: width - count)
    }
    /// Right-justifies to `width`.
    func padLeft(_ width: Int) -> String {
        count >= width ? self : String(repeating: " ", count: width - count) + self
    }
}
