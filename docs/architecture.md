# How it is put together

## The shape of it

Pure logic is kept away from anything that can fail at runtime, so the parts
that are hard to get right are the parts that are cheap to test. Everything in
the first group runs with no printer, no network and no graphics context.

```
Units          points, millimetres and IPP hundredths as three distinct types
IPPCore        IPP 2.0 codec — value types, no I/O at all
Imposition     page order, per-page fitting, N-up. Pure maths, no PDFKit

Capabilities   printer attributes -> trays, supplies, limits
JobBuilder     request + capabilities + calibration -> a job, or reasons why not
DriverBackend  the CUPS/Xerox route, for what IPP cannot carry

IPPClient      HTTP transport and IPP operations
ESCL           scanning: capabilities, settings, job flow
PDFInspect     what a source PDF actually contains
PDFWriter      applies an imposition to a PDF
PrinterSession job records and state

DeviceCalibration  the facts only a test print can establish
Presets            saved setups
PrimeLinkApp       the window
primelinkctl       the CLI, and the project's test harness
```

Three boundaries carry most of the weight:

**`Units` exists because three unit systems meet here** — PDF points, the
millimetres the manuals speak, and the hundredths of a millimetre IPP uses
(`29700` is 297.00 mm). Each is a distinct type, so mixing them is a compile
error rather than a misfolded sheet.

**`Imposition` has no dependency on PDFKit or CoreGraphics.** It returns a plan
of placements and transforms; `PDFWriter` applies it. That is what makes page
order and geometry testable by property tests over every page count from 4 to
400, rather than by printing and squinting.

**`DeviceCalibration` holds what only paper can settle** — whether the device
imposes, which duplex flip axis is right, sheet rotation, emission order, the
stitcher's minimum. Gathering those costs sheets and someone's attention, so
they are captured once, in one place, and persisted, rather than scattered as
constants.

## Two routes for a print job

Some of this printer's features cannot be expressed over IPP at any level of
effort: the vendor's PPD options emit no PostScript and are serialised into
XCPT by Xerox's own filter chain (see
[device-facts.md](device-facts.md#the-vendor-driver-is-a-vocabulary-not-a-protocol)).

So a job takes one of two routes, chosen automatically:

| | Straight to the printer (IPP) | Through the Xerox driver |
|---|---|---|
| Carries | media, finishings, sides, colour, quality, copies, page ranges, `overrides`, output bin, content-optimise | secure/sample/delayed print, tri-folds, square fold, trim, tabs, separators, image shift, accounting, covers on *differing* stock |
| Imposition | ours | the driver's |
| Dry run | `Validate-Job`, real and free | none |
| Depends on | nothing | a correctly bound CUPS queue |

`DriverJobRequest.needsDriver` decides. Ordinary jobs and plain booklet folds
stay on IPP, where imposition is under our control and a job can be checked
against the device before a sheet moves. The interface says which route a job
took and why, rather than it happening invisibly.

Before sending, the driver route checks every option against what the queue
actually offers, so a mismatch surfaces in the app rather than being silently
dropped by CUPS.

## Four protocols

The same four Xerox's own "Print and Scan Experience" app uses — confirmed by
running `strings` over its binary, which was a useful check that the
architecture was not eccentric.

- **IPP** — printing, job control, capabilities, supplies.
- **eSCL** — scanning. Flatbed and duplex feeder, to PDF or JPEG.
- **SNMP** — the detail IPP omits: per-tray media names, absolute sheet counts,
  installed modules, page counters.
- **The web interface** — administration, embedded rather than reimplemented
  badly.

## Imposition, in particular

A booklet page is fitted in two steps, and both matter:

1. **Source page → finished page**, per page, with no upper clamp. Upscaling is
   the point: an A5 page in an A4 booklet must grow. Fitting rather than
   filling means nothing is ever cropped — a shape mismatch becomes an even
   margin instead.
2. **Finished page → its cell on the sheet**, which *does* clamp at 1.0. That
   clamp stops the 1 mm ISO surplus stretching A5-on-A4: two A5 widths are
   296 mm against A4's 297.

Doing this per page is what makes a mixed-size document come out right. It is
also why the sheet is a parameter rather than `2 × the page`: doubling only
lands exactly on a stock size for A4→A3, and a page box that disagrees with the
media by a millimetre is exactly what lets a device silently rescale a job.

The emitted page box is **portrait, matching the media exactly**, with the
content rotated 90°. IPP can only name A3 in portrait (`x=29700, y=42000`;
there is no landscape keyword), so authoring the page landscape would leave the
device to rotate — and interact unpredictably with scaling. This way nothing
downstream needs to rotate or scale, and `print-scaling=none` has nothing to do.
