# PrimeLink

A macOS app for a Fuji Xerox PrimeLink C9065 — printing, scanning, the job queue
and the machine's own settings, in one window.

It began as a booklet tool, and that is still what it does best: drop a PDF, and
it reads the page size, works out that an A4 booklet needs A3 sheets, checks that
a tray actually holds A3 **fed short-edge-first** (folding does not work
otherwise), splits the document into booklets the stitcher can handle, and sends
the job. The rule lives in the app rather than in your memory.

## What it covers

| Section | What it does |
|---|---|
| **Print — Booklet** | Folded, saddle-stapled booklets. **Any PDF, any size**: pick the finished page size and the document is scaled to fit, with the sheet and tray derived. Nothing is ever cropped |
| **Print — Document** | Ordinary jobs: staple, hole punch, duplex, tray, colour, quality, collate, **covers on their own stock**, **pages per sheet**, page ranges, output bin, content optimisation |
| **Scan** | Flatbed or **duplex document feeder**, 250 sheets, up to A3, 200–600 dpi, to PDF or JPEG in your Downloads |
| **Jobs** | The live queue — hold, release, cancel, pause the printer, clear the queue |
| **Printer** | Trays with paper *and feed direction*, toner and drum levels, the device's own alert text |
| **Settings** | The printer's own CentreWare interface, embedded rather than badly reimplemented |

Running through all of it: **saved setups**. Name a configuration — "Course
handbook: A4 booklet, 2 copies, black and white", "Archive: duplex 300 dpi,
drop blanks" — and run it again in one click. Xerox calls these one-touch
workflows; the idea is theirs, the implementation is not.

Four protocols do the work, and they are the same four Xerox's own
"Print and Scan Experience" app uses: **IPP** for printing and job control,
**eSCL** for scanning, **SNMP** for detailed status, and the web interface for
administration.

Print jobs take one of two routes, chosen automatically. Most go **straight to
the printer over IPP**, where imposition stays under our control and the job can
be checked against the device before a sheet moves. Jobs needing something IPP
cannot express — secure print, tri-folds, separators, image shift, accounting,
or covers on differing stock — go **through the Xerox driver queue**, because
those options emit no PostScript and are serialised into XCPT by Xerox's own
filter. The interface says which route a job took and why.

Some things genuinely cannot be reached from a Mac and are not pretended at:
copying is a walk-up function, faxing has no network path on this device, and
secure/delayed print are documented only as PJL over port 9100, which wraps
PCL or PostScript rather than the PDF path used here.

## Why this exists

The vendor driver knows how to make booklets and knows what A3 is, but will not
connect the two: you pick booklet mode, and then you must separately remember to
change the paper to A3. Miss that and the job is wrong.

Three other things were found along the way, all of which made it worse:

- The `PrimeLink_C9065` print queue on this Mac is bound to an **AltaLink B8045**
  PPD — a mono 45 ppm office machine. The correct PrimeLink PPD was on disk,
  unused, the whole time.
- In *that* B8045 PPD the default finisher setting is constrained against every
  fold option, and CUPS silently rewrites the fold to "None" rather than saying
  so. (The correct C9065 PPD has no such constraint — checked directly. The
  trap is real but it belongs to the wrong PPD being bound, not to the right
  one.)
- A PPD cannot express "A4 content implies an A3 sheet" at all. It can only
  declare options and forbid combinations. That is why no driver does this for
  you, and why the fix is an app rather than a better PPD.

## Using it

    make app && open Bundle/PrimeLink.app

Drop a PDF on the Print section, or on the Dock icon. The toolbar shows the
printer and what is in each tray; a tray that can fold is marked with a vertical
arrow. Every section says what will happen before anything moves.

## The command line

`primelinkctl` is the same engine without the window, and doubles as the project's
test harness.

    swift run primelinkctl status              # state, trays, supplies
    swift run primelinkctl trays               # which trays can fold, and why
    swift run primelinkctl inspect file.pdf    # what a PDF really contains
    swift run primelinkctl print file.pdf --dry-run
    swift run primelinkctl print file.pdf --copies 3
    swift run primelinkctl validate            # attribute probes, consumes no paper
    swift run primelinkctl calibrate --pages 8 --submit   # the test print
    swift run primelinkctl scan-caps           # what the scanner can do
    swift run primelinkctl scan --duplex --dpi 300
    swift run primelinkctl jobs                # what is in the queue
    swift run primelinkctl nup file.pdf --per-sheet 4

## Two details worth knowing

**The preview shows the real imposed sheets**, not a drawing of them. A
schematic generated separately can agree with itself while disagreeing with what
the printer receives, which would hide exactly the rotation and page-order
mistakes a preview exists to catch.

**Blank-page removal is tuned against measurements.** A genuinely blank page
scanned from this machine's glass carries 0.0009% ink coverage; a page of
ordinary text carries 4–5%. The threshold sits at 0.02% — two decades above the
noise floor, two decades below real content — and the detector reads the paper
brightness from the page itself, so an off-white original is not mistaken for a
covered one. If every page looks blank the scan is returned untouched, because
silently producing nothing is worse than producing blanks.

## What was measured, not assumed

Several things could not be settled from manuals or from the printer's own
attribute list, so they were settled by printing test sheets and looking at them.
They live in `Sources/DeviceCalibration`.

| Question | Answer | How |
|---|---|---|
| Does the printer impose booklets itself? | **No** | Test print: two full A4 pages per A3 side |
| Which duplex flip axis? | `two-sided-short-edge` | Test print, agreeing with the vendor's own `DuplexTumble` |
| Sheet rotation | counter-clockwise | Square mark landed top-left, not mirrored |
| Sheet order | outermost first | An 8-page booklet read 1–8 |
| Does `finishings=13` staple? | **Yes**, from two sheets up | A one-sheet booklet folds but does not staple — a stitcher minimum, not a fault |
| How many `overrides` per job? | **Exactly one** | Two collections come back `successful-ok-ignored-or-substituted-attributes`. One override listing several page ranges is accepted cleanly |

Two more that cost an afternoon each if you do not know them:

- **`Accept-Encoding: gzip` gets HTTP 406 from this printer.** URLSession adds it
  by default. The client sends `identity`. The same bytes succeed without it.
- **`ipp-attribute-fidelity` is advertised as supported and is rejected in
  practice.** So the printer cannot be asked to refuse rather than substitute,
  and every reply has to be checked for silently dropped attributes instead.
- **The printer can reply with something RFC 8010 does not describe.** Refusing a
  multi-value `overrides`, it answers with an `unsupported-attributes` group whose
  only entry has a zero-length name and no attribute before it. The decoder keeps
  it as a nameless attribute rather than failing, because an unreadable reply is
  worse than an unusual one.

## Layout

Pure logic is kept away from anything that can fail at runtime, so the parts that
are hard to get right are the parts that are cheap to test.

    Sources/
      Units/              points, millimetres and IPP hundredths as distinct types
      IPPCore/            IPP 2.0 codec — no I/O at all
      IPPClient/          HTTP transport and IPP operations
      ESCL/               scanning: capabilities, settings, job flow
      Capabilities/       printer attributes -> trays, supplies, limits
      Imposition/         page order, per-page fitting, N-up. Pure maths, no PDFKit
      PDFInspect/         what a source PDF actually contains
      PDFWriter/          applies an imposition to a PDF
      DeviceCalibration/  the facts only a test print can establish
      JobBuilder/         request + capabilities -> a job, or the reasons why not
      DriverBackend/      the CUPS/Xerox route, for what IPP cannot carry
      PrinterSession/     job records and state
      Presets/            saved setups
      PrimeLinkApp/       the window
        Models/           observable state
        Views/            shared pieces
          Sections/       one file per sidebar section
      primelinkctl/       the CLI and test harness
    Tests/
      TestSupport/        the recorded fixtures, shared by every suite
      …Tests/             one suite per module
    Fixtures/             recordings from the real machine
    Resources/            Info.plist, icon source
    Packaging/            disk-image readme

`swift test` runs 171 tests with no printer and no network: the codec is proved
byte-for-byte against a recorded response from the real machine, the imposition
maths is checked by property tests over every page count from 4 to 400, and the
scanner parser runs against the device's real capabilities document.

## Building without Xcode

This machine has Command Line Tools only, so there is no `xcodebuild`, no
`actool`, and swift-testing's framework is off the default search path. The
`Makefile` carries the flags that make it work; use `make test` rather than
`swift test` directly. The app bundle is assembled by hand and ad-hoc signed,
and the icon is rasterised from a PDF with `sips` and `iconutil`.

## Known limits

- **A5-on-A4 booklets are currently impossible.** Folding needs short-edge feed,
  and no tray holds A4 that way round. Tray 2 is empty and would enable it.
- Landscape source pages are refused rather than guessed at: two landscape A4s
  side by side are not a standard sheet, and the folder can only crease across
  the direction of travel.
- Tray levels come from IPP as a percentage, not a sheet count, so the
  "will this run out" warning is approximate. SNMP has the real number.
