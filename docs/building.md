# Building, and sharing the result

## Without Xcode

This project is built with Command Line Tools only — no Xcode.app. That has
three consequences, all handled by the `Makefile`:

**swift-testing is present but off the search path.** Its framework ships inside
Command Line Tools, but SwiftPM does not find it, and then does not find it
again at runtime. It needs one `-F` and two `-rpath` flags. Without them
`swift test` fails first with "no such module 'Testing'" and then twice more on
`dlopen`. Use `make test` rather than `swift test` directly.

**There is no `xcodebuild`, `actool` or `.xcassets`.** The app bundle is
assembled by hand — `Info.plist`, the binary, `PkgInfo` — and the icon is
rasterised from a PDF with `sips` and joined with `iconutil`.

**`swift build --arch arm64 --arch x86_64` needs `xcbuild`**, which also ships
with Xcode.app. The universal binary is instead built as two slices and joined
with `lipo`; `make universal` does it.

## Targets

    make test              run the suite: no printer, no network
    make check FILTER=…    run one suite
    make build             debug build
    make app               assemble and ad-hoc sign PrimeLink.app
    make dmg               a shareable disk image
    make fixture           re-record the printer capability fixture (read-only)

## Two Info.plist keys that are not optional

Both fail *silently*, which is what makes them worth stating:

- **`NSAppTransportSecurity` → `NSAllowsLocalNetworking`.** The printer speaks
  plain HTTP on port 631. App Transport Security blocks that by default, and
  every request simply never completes.
- **`NSLocalNetworkUsageDescription`.** macOS 15+ requires consent before an app
  may reach devices on the local network. Without the key the prompt never
  appears and connections hang with no error at all.

A SwiftPM executable using SwiftUI also gets no menu bar or proper activation
outside a bundle — always `open Bundle/PrimeLink.app`, never the bare binary.

## Sharing it

`make dmg` produces a universal disk image with an Applications symlink.

**It is ad-hoc signed, not notarised.** There is no Apple Developer certificate
behind it, so Gatekeeper on another Mac will refuse it and will probably claim
it is "damaged". It is not — that is what macOS says about anything it cannot
trace to a registered developer. Right-click → Open does **not** work for this
signature type. The recipient has to run, once:

    xattr -d com.apple.quarantine /Applications/PrimeLink.app

`Packaging/dmg-readme.txt` is bundled into the image and explains this, so it
does not have to be explained each time.

Making it just work for other people needs a paid Apple Developer account and
notarisation.
