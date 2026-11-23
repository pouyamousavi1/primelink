# What is left

## Known gaps

Each is small, and each can currently mislead someone reading the code or using
the app.

1. **The passthrough send path is not wired.** `AppModel.printBooklet()` and the
   CLI both ignore `plan.mode`, so if `DeviceCalibration.deviceImposes` were
   ever set true the renderer would throw rather than sending the document
   unchanged. The plan supports passthrough and is tested; the send path does
   not branch on it.

2. **Three `Finding.Code` cases are never produced** — `mixedPageSizes`,
   `landscapeSource`, `inkInUnprintableMargin`. `PDFInspect` covers the first two
   as a separate, non-blocking `DocumentIssue` type that never crosses into
   `JobBuilder`. Wire them or remove them.

3. **`media-*-margin-supported` is never parsed**, so `BookletOptions.deviceMargin`
   is a hardcoded 4.1 mm that the device could have told us. The tests already
   prove the value is in the response.

4. **Landscape source pages are not refused**, though the README once implied
   they were. Two landscape A4s side by side are 1684 × 595 pt, not A3, and the
   correct target would need a fold the booklet maker cannot make. It should be
   an explicit, explained choice — rotate or refuse — never a silent guess.

## Open questions

**SquareFold Trimmer and full configuration confirmed.** The owner confirmed
the full brochure configuration, including the Production Ready Booklet Maker
Finisher and SquareFold Trimmer. The Mac queue is set via the in-app
“Match print queue to hardware” button, behind the macOS administrator prompt.
See [device-facts.md](device-facts.md#unresolved).

## Not reachable, and not pretended at

- **Copy-only features** need the walk-up panel; this app cannot start a copy job.
- **Fax** has no IPP path; Xerox does it through the driver's LanFax module.
- **Releasing a held or secure job** is panel-only by design. The app can send
  such a job; it cannot release it, and says so.
- **Device administration** — address book, network, security — lives in
  CentreWare behind a login. It is embedded as a tab rather than reimplemented.
- **Fiery server features** require a Fiery server; this device runs the integrated server.
- **Device-side scan destinations** — email, SMB, FTP, USB, mailbox and Job Flow —
  are not exposed through eSCL.
- **Feeding the post-process Inserter** is not a PPD InputSlot.
- **Crease positions and trim width** have no exposed Mac control.
- **Decurler settings** stay at the device.
- **AMR/ASR and security settings** live in the CentreWare tab.
- **TIFF/XPS scan output** is unavailable; eSCL offers PDF and JPEG only.
- **Monarch envelopes** are 98 mm wide, below the device's 100 mm custom minimum.

## Ideas

- **A5-on-A4 booklets** are implemented but unusable until A4 is loaded
  short-edge-first. Tray 2 is empty and would enable them; the app explains this
  when asked for one.
- **Bonjour discovery** instead of a typed address. The printer advertises
  `_ipp._tcp`, and `Identify-Printer` could confirm the right machine by
  flashing its panel.
- **Per-tray sheet counts via SNMP** would turn the "will this run out" warning
  from a percentage guess into arithmetic.
