import Foundation
import IPPCore
import IPPClient
import Units

// Milestone 0.2. Validate-Job asks the firmware whether it would accept a job
// built from exactly these attributes, without printing anything. It is the
// cheapest way to delete several unknowns at once.
//
// Caveat worth keeping in mind while reading results: Validate-Job checks
// whether attributes are *supported*, not whether the job is physically
// feasible. A pass is necessary, not sufficient.

func mediaCol(
    size: PaperSize,
    source: String? = nil,
    type: String? = nil
) -> IPPAttribute {
    var members: [IPPAttribute] = [
        IPPAttribute(name: "media-size", value: .collection([
            IPPAttribute(name: "x-dimension", value: .integer(size.ippSize.xDimension.value)),
            IPPAttribute(name: "y-dimension", value: .integer(size.ippSize.yDimension.value)),
        ]))
    ]
    if let source { members.append(IPPAttribute(name: "media-source", value: .keyword(source))) }
    if let type { members.append(IPPAttribute(name: "media-type", value: .keyword(type))) }
    return IPPAttribute(name: "media-col", value: .collection(members))
}

/// The attribute set the app intends to send for an A4-on-A3 booklet.
func baseBookletAttributes() -> [IPPAttribute] {
    [
        mediaCol(size: .a3, source: "tray-1"),
        IPPAttribute(name: "sides", value: .keyword("two-sided-short-edge")),
        IPPAttribute(name: "finishings", value: .enumValue(13)),
        IPPAttribute(name: "print-scaling", value: .keyword("none")),
        IPPAttribute(name: "print-color-mode", value: .keyword("monochrome")),
        IPPAttribute(name: "copies", value: .integer(1)),
        IPPAttribute(name: "sheet-collate", value: .keyword("collated")),
        IPPAttribute(name: "multiple-document-handling",
                     value: .keyword("separate-documents-collated-copies")),
    ]
}

// Measured, not assumed: ipp-attribute-fidelity appears in this device's
// job-creation-attributes-supported list, yet Validate-Job returns it under
// unsupported-attributes every single time. The advertised accept-list is not
// truthful about it, so it is deliberately absent from the baseline above.
// Consequence: we cannot ask this printer to reject rather than substitute, so
// the client must inspect unsupported-attributes on every submission instead.

private func replacing(
    _ base: [IPPAttribute],
    set replacements: [IPPAttribute] = [],
    removing names: Set<String> = []
) -> [IPPAttribute] {
    var out = base.filter { !names.contains($0.name) }
    for r in replacements {
        if let i = out.firstIndex(where: { $0.name == r.name }) { out[i] = r } else { out.append(r) }
    }
    return out
}

struct Probe {
    let label: String
    let question: String
    let attributes: [IPPAttribute]
}

func cmdValidateMatrix(client: IPPClient) async throws {
    let base = baseBookletAttributes()

    var probes: [Probe] = [
        Probe(label: "baseline",
              question: "does the intended booklet attribute set validate at all?",
              attributes: base),

        Probe(label: "finishings=13 only",
              question: "is booklet-maker accepted with nothing else set?",
              attributes: [
                mediaCol(size: .a3, source: "tray-1"),
                IPPAttribute(name: "finishings", value: .enumValue(13)),
              ]),

        Probe(label: "finishings=10 (fold)",
              question: "fallback if 13 turns out to impose: fold without stitching",
              attributes: replacing(base, set: [
                IPPAttribute(name: "finishings", value: .enumValue(10)),
              ])),

        Probe(label: "finishings-col=booklet-maker",
              question: "is the template form accepted as well as the enum?",
              attributes: replacing(base, set: [
                IPPAttribute(name: "finishings-col", value: .collection([
                    IPPAttribute(name: "finishing-template", value: .keyword("booklet-maker")),
                ])),
              ], removing: ["finishings"])),

        Probe(label: "sides=two-sided-long-edge",
              question: "is the other flip axis also accepted? (M0.5 decides which is right)",
              attributes: replacing(base, set: [
                IPPAttribute(name: "sides", value: .keyword("two-sided-long-edge")),
              ])),

        Probe(label: "media-col + media-type=stationery",
              question: "does naming the media type still validate?",
              attributes: replacing(base, set: [
                mediaCol(size: .a3, source: "tray-1", type: "stationery"),
              ])),

        Probe(label: "media + media-col together",
              question: "expected to conflict — confirms we must send only media-col",
              attributes: replacing(base, set: [
                IPPAttribute(name: "media", value: .keyword(PaperSize.a3.ippKeyword)),
              ])),

        Probe(label: "job-pages-per-set=8",
              question: "THE BIG ONE: is device-side signature division reachable over IPP?",
              attributes: replacing(base, set: [
                IPPAttribute(name: "job-pages-per-set", value: .integer(8)),
              ])),

        Probe(label: "number-up=2",
              question: "expected to fail — confirms the printer will not N-up for us",
              attributes: replacing(base, set: [
                IPPAttribute(name: "number-up", value: .integer(2)),
              ])),

        Probe(label: "A4 booklet from tray-3 (long-edge feed)",
              question: "does IPP itself object to folding LEF stock, or only the manual?",
              attributes: replacing(base, set: [
                mediaCol(size: .a4, source: "tray-3"),
              ])),

        Probe(label: "ipp-attribute-fidelity=true",
              question: "advertised as supported — is it really? (measured: no)",
              attributes: replacing(base, set: [
                IPPAttribute(name: "ipp-attribute-fidelity", value: .boolean(true)),
              ])),

        Probe(label: "print-scaling=auto (the default)",
              question: "the default we must always override; does none differ?",
              attributes: replacing(base, set: [
                IPPAttribute(name: "print-scaling", value: .keyword("auto")),
              ])),

        Probe(label: "copies=3 collated",
              question: "three separately stitched booklets in one job?",
              attributes: replacing(base, set: [
                IPPAttribute(name: "copies", value: .integer(3)),
              ])),

        Probe(label: "print-color-mode=color",
              question: "accepted even with all three colour drums at 0%?",
              attributes: replacing(base, set: [
                IPPAttribute(name: "print-color-mode", value: .keyword("color")),
              ])),
    ]

    // Plain-job finishing combinations. Staple and punch are separate enums and
    // IPP allows a 1setOf, but whether this device honours both at once is not
    // something the attribute list answers.
    let plainBase: [IPPAttribute] = [
        IPPAttribute(name: "media", value: .keyword(PaperSize.a4.ippKeyword)),
        IPPAttribute(name: "sides", value: .keyword("two-sided-long-edge")),
        IPPAttribute(name: "print-color-mode", value: .keyword("monochrome")),
        IPPAttribute(name: "copies", value: .integer(1)),
    ]
    let finishingProbes: [(String, [Int])] = [
        ("staple top-left (20)", [20]),
        ("staple dual-left (28)", [28]),
        ("punch dual-left (74)", [74]),
        ("punch quad-left (82)", [82]),
        ("staple 28 + punch 74 together", [28, 74]),
        ("staple 20 + punch 82 together", [20, 82]),
        ("jog-offset (14)", [14]),
        ("staple generic (4)", [4]),
        ("punch generic (5)", [5]),
    ]
    for (label, enums) in finishingProbes {
        probes.append(Probe(
            label: label,
            question: "plain-job finishing: is this accepted?",
            attributes: plainBase + [
                IPPAttribute(name: "finishings", values: enums.map { .enumValue($0) }),
            ]
        ))
    }
    probes.append(Probe(
        label: "page-ranges 2-5",
        question: "can plain jobs print a subset of pages?",
        attributes: plainBase + [
            IPPAttribute(name: "page-ranges", value: IPPValue(
                tag: .rangeOfInteger, content: .range(lower: 2, upper: 5))),
        ]
    ))

    // Per-page media. This is how covers, inserts and exception pages are done
    // natively, so whether the device really honours `overrides` decides
    // whether a whole feature group is reachable without the vendor driver.
    func override(pages: (Int, Int), source: String, type: String? = nil) -> IPPAttribute {
        var media: [IPPAttribute] = [
            IPPAttribute(name: "media-source", value: .keyword(source)),
        ]
        if let type { media.append(IPPAttribute(name: "media-type", value: .keyword(type))) }
        return IPPAttribute(name: "overrides", value: .collection([
            IPPAttribute(name: "pages", value: IPPValue(
                tag: .rangeOfInteger,
                content: .range(lower: Int32(pages.0), upper: Int32(pages.1)))),
            IPPAttribute(name: "media-col", value: .collection(media)),
        ]))
    }

    probes.append(Probe(
        label: "overrides: front cover from another tray",
        question: "THE BIG ONE: are covers on different stock reachable over IPP?",
        attributes: plainBase + [override(pages: (1, 1), source: "tray-3")]))

    probes.append(Probe(
        label: "overrides: front and back cover",
        question: "two overrides in one job — a 1setOf of collections",
        attributes: plainBase + [IPPAttribute(name: "overrides", values: [
            override(pages: (1, 1), source: "tray-3").values[0],
            override(pages: (20, 20), source: "tray-3").values[0],
        ])]))

    // `pages` is itself a 1setOf rangeOfInteger, so both covers may belong in
    // one override rather than two.
    probes.append(Probe(
        label: "overrides: both covers in ONE override",
        question: "can one override name several page ranges?",
        attributes: plainBase + [IPPAttribute(name: "overrides", value: .collection([
            IPPAttribute(name: "pages", values: [
                IPPValue(tag: .rangeOfInteger, content: .range(lower: 1, upper: 1)),
                IPPValue(tag: .rangeOfInteger, content: .range(lower: 20, upper: 20)),
            ]),
            IPPAttribute(name: "media-col", value: .collection([
                IPPAttribute(name: "media-source", value: .keyword("tray-3")),
            ])),
        ]))]))

    probes.append(Probe(
        label: "overrides: two, adjacent pages",
        question: "is the limit the count of overrides, or the page numbers?",
        attributes: plainBase + [IPPAttribute(name: "overrides", values: [
            override(pages: (1, 1), source: "tray-3").values[0],
            override(pages: (2, 2), source: "tray-4").values[0],
        ])]))

    probes.append(Probe(
        label: "overrides: cover on heavyweight stock",
        question: "can an override name a media type as well as a tray?",
        attributes: plainBase + [override(pages: (1, 1), source: "tray-3",
                                          type: "stationery-heavyweight")]))

    probes.append(Probe(
        label: "overrides: exception page range",
        question: "a mid-document range on different paper",
        attributes: plainBase + [override(pages: (5, 8), source: "tray-3")]))

    for type in ["stationery-heavyweight", "cardstock", "stationery-coated", "transparency"] {
        probes.append(Probe(
            label: "media-type=\(type)",
            question: "is this stock type accepted on the whole job?",
            attributes: replacing(plainBase, set: [
                mediaCol(size: .a4, source: "tray-3", type: type),
            ], removing: ["media"])))
    }

    for optimise in ["text", "graphics", "text-and-graphics"] {
        probes.append(Probe(
            label: "print-content-optimize=\(optimise)",
            question: "content optimisation",
            attributes: plainBase + [
                IPPAttribute(name: "print-content-optimize", value: .keyword(optimise)),
            ]))
    }

    probes.append(Probe(
        label: "job-priority=100",
        question: "queue priority",
        attributes: plainBase + [IPPAttribute(name: "job-priority", value: .integer(100))]))

    for bin in ["auto", "stacker-1", "stacker-2", "tray-4"] {
        probes.append(Probe(
            label: "output-bin=\(bin)",
            question: "which output bin, if any, coexists with booklet-maker?",
            attributes: replacing(base, set: [
                IPPAttribute(name: "output-bin", value: .keyword(bin)),
            ])
        ))
    }

    Term.heading("Validate-Job matrix — no paper is consumed")
    Term.out("Endpoint \(client.endpoint.printerURI)\n")

    var passes = 0, changes = 0, failures = 0

    for probe in probes {
        do {
            let reply = try await client.validateJob(
                jobName: "bookletctl validate: \(probe.label)",
                jobAttributes: probe.attributes
            )
            let unsupported = reply.unsupportedAttributes
            let verdict: String
            if reply.status == .successfulOk && unsupported.isEmpty {
                verdict = "OK"; passes += 1
            } else if reply.status.isSuccess {
                verdict = "OK-WITH-CHANGES"; changes += 1
            } else {
                verdict = "REJECTED"; failures += 1
            }

            Term.out(probe.label.pad(40) + verdict)
            Term.out("    q: \(probe.question)")
            Term.out("    status: \(reply.status)")
            if !unsupported.isEmpty {
                for u in unsupported {
                    Term.out("    !! \(u.line)")
                }
            }
            Term.out("")
        } catch {
            failures += 1
            Term.out(probe.label.pad(40) + "ERROR")
            Term.out("    q: \(probe.question)")
            Term.out("    \(error)\n")
        }
    }

    Term.heading("Summary")
    Term.out("\(passes) clean · \(changes) accepted-with-changes · \(failures) rejected/error")
    Term.out("""

    Reading this: an attribute appearing under '!!' was not accepted as sent.
    'OK-WITH-CHANGES' means the device would silently alter the job.

    Two results are expected and load-bearing:
      · number-up=2 is refused, confirming the printer will not impose for us.
      · ipp-attribute-fidelity is refused even though the device advertises it
        in job-creation-attributes-supported. We therefore cannot ask this
        printer to reject rather than substitute, and must inspect
        unsupported-attributes on every real submission instead.

    Also note that a booklet from a long-edge-fed tray validates cleanly. IPP
    does not enforce the short-edge-feed requirement that folding needs, so
    that check is entirely this app's responsibility.
    """)
}
