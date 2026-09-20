# What is left

## Known gaps

Each is small, and each can currently mislead someone reading the code or using
the app.

1. **The passthrough send path is not wired.** `AppModel.printBooklet()` and the
   CLI both ignore `plan.mode`, so if `DeviceCalibration.deviceImposes` were
   ever set true the renderer would throw rather than sending the document
   unchanged. The plan supports passthrough and is tested; the send path does
   not branch on it.

2. **`maxSheets` silently clamps.** The control offers 1–30 while
   `DeviceCalibration.apply` caps at 15. Values 16–30 are quietly reduced and
   nothing says so. Either raise the cap using the weight table in
   [device-facts.md](device-facts.md#capacities-and-constraints-from-the-manuals),
   or tell the user their choice was changed.

3. **Three `Finding.Code` cases are never produced** — `mixedPageSizes`,
   `landscapeSource`, `inkInUnprintableMargin`. `PDFInspect` covers the first two
   as a separate, non-blocking `DocumentIssue` type that never crosses into
   `JobBuilder`. Wire them or remove them.

4. **`media-*-margin-supported` is never parsed**, so `BookletOptions.deviceMargin`
   is a hardcoded 4.1 mm that the device could have told us. The tests already
   prove the value is in the response.

5. **Landscape source pages are not refused**, though the README once implied
   they were. Two landscape A4s side by side are 1684 × 595 pt, not A3, and the
   correct target would need a fold the booklet maker cannot make. It should be
   an explicit, explained choice — rotate or refuse — never a silent guess.

## Open questions

**Is a SquareFold Trimmer fitted?** Evidence now points to yes, but it is not
settled. See
[device-facts.md](device-facts.md#unresolved). The definitive source is the
printer's Configuration Report. Until then the controls stay gated on positive
detection.

**Which `XRFinisher` value is correct?** `PRBookletMakerFinisher` is inferred
from SNMP reporting a booklet maker, a puncher and a folder module. Low-risk to
have wrong: no `XRFinisher` value constrains `XRFoldOption` on the C9065 PPD —
it only gates hole punch, tri-fold and the trimmer. The same Configuration
Report would answer it.

## Not reachable, and not pretended at

- **Copying** is a walk-up function. No printer exposes it remotely.
- **Fax** has no IPP path; Xerox does it through the driver's LanFax module.
- **Releasing a held or secure job** is panel-only by design. The app can send
  such a job; it cannot release it, and says so.
- **Device administration** — address book, network, security — lives in
  CentreWare behind a login. It is embedded as a tab rather than reimplemented.

## Ideas

- **A5-on-A4 booklets** are implemented but unusable until A4 is loaded
  short-edge-first. Tray 2 is empty and would enable them; the app explains this
  when asked for one.
- **Bonjour discovery** instead of a typed address. The printer advertises
  `_ipp._tcp`, and `Identify-Printer` could confirm the right machine by
  flashing its panel.
- **Per-tray sheet counts via SNMP** would turn the "will this run out" warning
  from a percentage guess into arithmetic.
