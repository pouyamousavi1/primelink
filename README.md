# PrimeLink

A macOS app for a Fuji Xerox PrimeLink C9065 — printing, scanning, the job
queue and the machine's own settings, in one window.

It began as a booklet tool, and that is still what it does best. Drop a PDF,
choose what size the finished pages should be, and it works out that an A4
booklet needs A3 sheets, checks that a tray actually holds A3 **fed
short-edge-first** (folding does not work otherwise), scales the document to fit
without cropping anything, splits it into booklets the stitcher can handle, and
sends the job. The knowledge lives in the app rather than in your memory.

## Why it exists

The vendor driver knows how to make booklets and knows what A3 is, but will not
connect the two: you pick booklet mode, then must separately remember to change
the paper. Miss that and the job is wrong.

A PPD cannot fix this. It can only *declare* options and forbid combinations —
it has no way to express "A4 content implies an A3 sheet". That is why no driver
does this for you, and why the fix is an app rather than a better PPD.

Along the way it turned out the Mac's print queue for this machine had been
bound to an **AltaLink B8045** PPD — a mono, 45 ppm office printer — with the
correct PrimeLink PPD sitting unused on disk. That is fixed too, so booklet
settings now behave when printing from Word or Pages as well.

## What it covers

| Section | What it does |
|---|---|
| **Print — Booklet** | Any PDF, any size: pick the finished page size and it scales to fit. Paper, tray and page order all derived; text watermarks |
| **Print — Document** | Staple, punch, duplex, colour, quality, covers on their own stock, pages per sheet, page ranges, output bin; envelopes and XLS from the bypass; text watermarks |
| **Print — Driver** | Square fold, trim, coil punch, trays 6–7, save to mailbox, delay and gloss |
| **Scan** | Flatbed or **duplex feeder**, 250 sheets, up to A3, 200–600 dpi, to PDF or JPEG, with blank sides dropped automatically; original type, image adjustments, file size and searchable PDF on the Mac |
| **Jobs** | The live queue — hold, release, cancel, pause, clear |
| **Printer** | Trays with paper *and feed direction*, toner and drum levels with Xerox part numbers and yields, the device's own alert text |
| **Settings** | The printer's own CentreWare interface, embedded rather than badly reimplemented |

Saved setups run through all of it: name a configuration — "Course handbook:
A4 booklet, 2 copies, black and white" — and run it again in one click.

Some things genuinely cannot be reached from a Mac and are not pretended at:
copying is a walk-up function, faxing has no network path on this device, and
releasing a held job is panel-only. See [docs/roadmap.md](docs/roadmap.md).

## Using it

    make app && open Bundle/PrimeLink.app

Drop a PDF on the Print section, or on the Dock icon. Set the printer's address
at the foot of the sidebar. The toolbar shows what is in each tray; a tray that
can fold is marked with a vertical arrow. Every section says what will happen
before anything moves.

## Documentation

- **[docs/device-facts.md](docs/device-facts.md)** — what this printer actually
  does, established by measurement rather than assumption. Start here if
  anything surprises you: several of its findings contradict what the
  documentation implies, and two are the difference between working and not.
- **[docs/architecture.md](docs/architecture.md)** — how the code is arranged,
  why print jobs take one of two routes, and how imposition works.
- **[docs/building.md](docs/building.md)** — building without Xcode, and what is
  needed to share the result.
- **[docs/cli.md](docs/cli.md)** — `primelinkctl`, which is also the test harness.
- **[docs/roadmap.md](docs/roadmap.md)** — known gaps, open questions, and what
  is out of reach.

## Tests

    make test

171 tests, no printer and no network required. The IPP codec is proved
**byte-for-byte** against a 195 KB reply recorded from the real machine; the
imposition maths is checked by property tests over every page count from 4 to
400; the scanner parser runs against the device's own capability document.

Note `make test` rather than `swift test` — swift-testing needs three extra
flags under Command Line Tools, and they live in the `Makefile`.

## Layout

```
Sources/
  Units/ IPPCore/ Imposition/          pure logic, no I/O
  Capabilities/ JobBuilder/ DriverBackend/
  IPPClient/ ESCL/ PDFInspect/ PDFWriter/ PrinterSession/
  DeviceCalibration/ Presets/
  PrimeLinkApp/     Models/ Views/Sections/
  primelinkctl/
Tests/
  TestSupport/      the recorded fixtures, shared by every suite
Fixtures/           recordings from the real machine
Resources/          Info.plist, icon source
Packaging/          disk-image readme
```

## Licence

MIT. See [LICENSE](LICENSE).
