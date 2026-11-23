# What the PrimeLink C9065 actually does

Everything here was established by measurement — querying the machine, or
printing a sheet and looking at it — rather than read from a specification and
assumed. Several of these contradict what the documentation implies, and two of
them are the difference between the app working and not working at all.

The machine this was measured against is a Fuji Xerox PrimeLink C9065, firmware
`1.146.1`, with a Finisher Type D2G (stitcher, folder, puncher, stacker) and a
Cooling Decurler Module.

---

## Transport

**Endpoint.** `ipp://<host>/ipp/print`, IPP 2.0, `uri-authentication-supported
= none`. Plain HTTP on port 631. Port 443 is open and the device advertises
`TLS=1.2`, but the handshake does not complete with the system TLS stack, so
`ipps` is not a usable route for IPP.

**`Accept-Encoding` must be `identity`.** URLSession adds
`Accept-Encoding: gzip, deflate, br` unless told otherwise, and this printer
answers that with **HTTP 406 Not Acceptable**. Measured: byte-identical requests
get 200 without the header and 406 with it. Consistent with its
`compression-supported = none`. This is not an optimisation — it is the
difference between working and not.

**Scanning is a different transport.** eSCL 2.63, and it *does* require HTTPS:
`http://<host>/eSCL/…` returns 301 to `https://`, whose certificate is
self-signed. The client accepts the server trust for the configured host only,
rather than disabling validation globally.

---

## IPP quirks

**`ipp-attribute-fidelity` is advertised and rejected.** It appears in
`job-creation-attributes-supported`, but Validate-Job returns it under
`unsupported-attributes` every time. The printer therefore cannot be asked to
refuse rather than substitute, so every reply must be inspected for silently
dropped attributes instead. Note that `successful-ok-ignored-or-substituted-
attributes` (0x0001) and `successful-ok-conflicting-attributes` (0x0002) are
*success* codes that mean the job was quietly altered.

**Exactly one `overrides` collection per job.** `overrides-supported` lists
`document-numbers, media, media-col, pages`, and a single override is accepted
cleanly. Two collections come back as 0x0001 with the attribute marked
unsupported, whatever page numbers they carry. But one override's `pages` is
itself a `1setOf rangeOfInteger`, so several ranges in *one* override work.

The practical consequence: front and back covers on the **same** stock are one
override and work natively. On **different** stock they would need two, which
only the vendor driver can express.

**The printer can reply with something RFC 8010 does not describe.** Refusing
that multi-value `overrides`, it answers with an `unsupported-attributes` group
whose only entry has a zero-length name and no attribute before it. A strict
decoder throws. The captured 78 bytes are in
`Fixtures/degenerate-unsupported-reply.bin`; the decoder keeps such an entry as
a nameless attribute, because an unreadable reply is worse than an unusual one.

**`number-up-supported = 1`**, a single integer, and the device refuses more.
Pages-per-sheet therefore has to be imposed on the host.

**`multiple-document-jobs-supported = false`**, so a booklet that exceeds the
stitcher's limit becomes several separate jobs rather than one job of several
documents.

---

## Booklets, settled by printing and looking

| Question | Answer | How it was established |
|---|---|---|
| Does the device impose booklets itself? | **No** | A test sheet came out with two full A4 pages per A3 side. Had it imposed, they would have been ~148 mm and four-up |
| Which duplex flip axis? | **`two-sided-short-edge`** | Numbered pages read 1,2,3,4 upright when folded. Corroborated by the PPD's `*XRAccelerator: "*XRBookletLayout True *Duplex DuplexTumble"` |
| Sheet rotation | **counter-clockwise** | A solid square printed top-left and an open circle top-right, as labelled — ruling out mirroring, which a rotation-only check would miss |
| Sheet emission order | **outermost first** | An 8-page booklet read 1–8 in order |
| Does `finishings=13` staple? | **Yes, from two sheets up** | A one-sheet booklet came out folded but unstapled; a two-sheet one was stapled. That is the stitcher's minimum, not a fault |

`finishings` enum **13 (`booklet-maker`)** is the handle to the folder and
stitcher. Enum 8 (`saddle-stitch`) is *not* advertised, despite the hardware
being present.

---

## Paper, and why feed direction decides correctness

The User Guide states it in four separate places (p.56, p.72, p.254, p.272):

> To use the folding option, a short-edge feed (SEF) document orientation is
> required. Select a paper tray that contains SEF stock.

The physics agrees: the fold bar descends across the paper path, so the folded
dimension must run along the path, which means the short edge leads.

**IPP does not enforce this.** A booklet job from a long-edge-fed tray validates
cleanly and emerges unfoldable. Enforcing it is entirely the application's job —
which is why this app selects trays by feed direction and refuses rather than
falling back to `media-source=auto`.

Two reporting quirks worth knowing:

- A tray whose media type the firmware reports as `Other` is **omitted from
  `media-col-ready`** entirely. It still feeds; it must be targeted explicitly.
  The app reconstructs such trays from `printer-input-tray`, deriving feed
  direction from the feed and cross-feed dimensions (feed > cross-feed means the
  short edge leads).
- Tray levels come from IPP only as a **percentage**, never a sheet count. A
  precise pre-flight needs SNMP.

**All four margins are 4.1 mm and there is no borderless mode.** Two A4 pages
2-up on A3 fill the sheet exactly, so at 1:1 the outer 4.1 mm of head, foot and
fore-edge is lost — the spine loses nothing.

---

## Capacities and constraints, from the manuals

Saddle stitch by paper weight (UG p.309), in sheets:

| g/m² | Uncoated | Coated |
|---|---|---|
| 60–90 | 30 | 25 |
| 91–105 | 20 | 25 |
| 106–128 | 15 | — |
| 129–176 | 10 | — |
| 177–220 | 5 | — |
| 221–256 | 4 | — |
| 257–350 | 3 | — |

The app treats these as two separate numbers, which matters:

- **30 sheets** is the default — the full capacity, so a document becomes one
  booklet whenever it physically can. Splitting costs whoever collects the
  output more than a thicker spine costs the reader.
- **30 sheets** is also the hard ceiling, enforced regardless of what is asked
  for, because an over-limit stitch risks a jam.

On stock heavier than about 90 g/m² the real capacity is lower — 20 at 91–105,
15 at 106–128 — and nothing in IPP reports what weight is loaded, so the setting
has to come down by hand. A booklet over 20 sheets gets one quiet line saying so.

They were conflated at first, with a single value of 15 taken from SAG p.221
(where the vendor's fold calibration is anchored at 2-sheet and 15-sheet stacks).
That was too cautious, and worse, the control offered up to 30 while the limit
silently reduced anything above 15 — so raising it appeared to do nothing. A
preference and a physical ceiling are different things and are now modelled
separately.

In practice: **one booklet holds up to 120 pages**. A 127-page document is 32
sheets, over the ceiling, so it cannot be one booklet however the setting is
adjusted — it becomes two of 16.

Other limits the app encodes:

- **Punch**: metric sizes give 2 or 4 holes, US sizes 2 or 3 (UG p.308). The
  weight range for punching is *narrower* than for stapling — 52–220 g/m²
  uncoated.
- **Tri-folds**: 60–90 g/m² uncoated only. C and Z on Letter/A4; Z-half on
  Tabloid/A3/B4. They can only be delivered to the C/Z tray (UG p.255, p.257).
- **Booklet tray**: 20 sets, or 16 once a set reaches 17 sheets (UG p.307).
- The device decides stapling from the **declared** paper weight, not what is
  actually in the tray (UG p.309) — so what a job says about weight has real
  consequences.

---

## The vendor driver is a vocabulary, not a protocol

**70 of the PPD's 75 options emit no PostScript at all** (`: ""`). Only
`PageSize`, `PageRegion`, `InputSlot`, `Duplex` and `Collate` carry any.
Everything else — covers, inserts, secure print, folds, tabs, accounting — is
serialised by `/Library/Printers/Xerox/Filters/pstoxrps.app` into **XCPT 1.1.0**
(`*XRPrintInstructionFormat: "XCPT"`), a proprietary Xerox print ticket.

Those features therefore cannot be reached by naming PPD keywords in IPP
attributes. They are only reachable by routing a job through the Xerox filter
chain — which is why this app has a second backend. See
[architecture.md](architecture.md).

Two rules the vendor applies to every job, which the driver backend mirrors:

- `*XRAccelerator: "*XRBookletLayout True *Duplex DuplexTumble"` — booklet
  layout forces short-edge flip. The same conclusion the test prints reached.
- Binding edge is **inferred from staple position**: twelve
  `XRStapleLocation`/`XRPunchLocation` → `XRFoldSide` mappings.

---

## Unresolved

The owner confirms the full Xerox brochure PC9BR-01U configuration is fitted:
two-tray Oversized HCF (trays 6–7), Production Ready Booklet Maker Finisher,
C/Z tri-fold unit, 2/4-hole punch, GBC AdvancedPunch Pro, SquareFold Trimmer and
LAN fax kit. The recorded IPP reply lists only trays 1–4 plus manual, and a
stitcher, folder, puncher and stacker. The app therefore trusts the owner's
declaration for the driver queue, using the in-app “Match print queue to
hardware” button with macOS administrator approval. The IPP route still gates
features on what the device reports.

**Earlier SquareFold evidence.** Originally recorded here as "not
fitted", on the strength of two absences: `printer-finisher` lists only
stitcher, folder, puncher and stacker, and SNMP `sysDescr` names no trimmer.
That inference does not hold. `hrDeviceDescr` names the unit
`Finisher Type D2G(Staple, Punch, Stack, Booklet, Sheet Trim, …` — truncated at
the MIB's field limit, but **Sheet Trim is in its own capability list** — and a
Cooling Decurler Module is present, which the User Guide names as the trimmer's
prerequisite (p.312, p.36). `TCBM`, which appears in `sysDescr`, is in none of
the three manuals.

The `prtFinisher` MIB group (1.3.6.1.2.1.43.30) is populated with twelve
subunits of types `16, 3, 8, 8, 8, 3, 4, 4, 6, 4, 6, 4`, but that enumeration
has not been checked against RFC 3806, so it is not evidence either way.

The printer's Configuration Report, from the control panel or CentreWare with
an admin login (`prop.htm` returns 401 anonymously), can corroborate the owner's
declaration independently.
