# PrimeLink — build without Xcode.app.
#
# This machine has Command Line Tools only, so swift-testing's framework is not
# on the default search path and is not found at runtime either. These four
# flag pairs are the whole trick; without them `swift test` fails first at
# "no such module 'Testing'", then twice more on dlopen. Keep them here rather
# than in anyone's shell history.

CLT         := /Library/Developer/CommandLineTools
TESTING_FW  := $(CLT)/Library/Developer/Frameworks
TESTING_LIB := $(CLT)/Library/Developer/usr/lib

TEST_FLAGS := \
  -Xswiftc -F$(TESTING_FW) \
  -Xlinker -F -Xlinker $(TESTING_FW) \
  -Xlinker -rpath -Xlinker $(TESTING_FW) \
  -Xlinker -rpath -Xlinker $(TESTING_LIB)

PRINTER ?= 192.168.22.24
APP     := Bundle/PrimeLink.app
ICONSET := Bundle/PrimeLink.iconset
CONFIG  ?= debug

.PHONY: all build test release ctl app icon clean fixture check dmg

all: build

build:
	swift build

release:
	swift build -c release

# A universal binary, so the app runs on Intel Macs as well as Apple silicon.
# SwiftPM's own --arch flag needs xcbuild from Xcode.app, which is not installed
# here, so the two slices are built separately and joined with lipo.
X86_SCRATCH := .build-x86
UNIVERSAL   := .build/release/PrimeLink-universal

universal:
	swift build -c release --product PrimeLinkApp
	swift build -c release --product PrimeLinkApp --scratch-path $(X86_SCRATCH) \
	  -Xswiftc -target -Xswiftc x86_64-apple-macos14.0 \
	  -Xcc -target -Xcc x86_64-apple-macos14.0
	lipo -create .build/release/PrimeLinkApp $(X86_SCRATCH)/release/PrimeLinkApp \
	  -output $(UNIVERSAL)
	@lipo -info $(UNIVERSAL)

test:
	swift test $(TEST_FLAGS)

# Run one suite or test by name, e.g. make check FILTER=Imposition
check:
	swift test $(TEST_FLAGS) --filter "$(FILTER)"

ctl:
	swift build --product primelinkctl
	@echo "-> .build/$(CONFIG)/primelinkctl"

# Re-record the printer capability fixture. Read-only against the device.
fixture:
	swift run primelinkctl get-attrs --host $(PRINTER) --raw-out Fixtures/get-printer-attributes.response.bin

# Assemble the .app by hand: no xcodebuild, no actool, no .xcassets.
app: universal
	$(RM) -r "$(APP)"
	mkdir -p "$(APP)/Contents/MacOS" "$(APP)/Contents/Resources"
	cp $(UNIVERSAL) "$(APP)/Contents/MacOS/PrimeLink"
	cp Resources/Info.plist "$(APP)/Contents/Info.plist"
	plutil -lint "$(APP)/Contents/Info.plist"
	printf 'APPL????' > "$(APP)/Contents/PkgInfo"
	$(MAKE) icon
	codesign --force --sign - "$(APP)"
	@echo "-> open $(APP)"

# Icon without actool: rasterise the PDF at each required size, then iconutil.
icon:
	@if [ -f Resources/icon-source.pdf ]; then \
	  $(RM) -r "$(ICONSET)"; mkdir -p "$(ICONSET)"; \
	  for s in 16 32 128 256 512; do \
	    sips -s format png -Z $$s Resources/icon-source.pdf --out "$(ICONSET)/icon_$${s}x$${s}.png" >/dev/null; \
	    d=$$((s*2)); \
	    sips -s format png -Z $$d Resources/icon-source.pdf --out "$(ICONSET)/icon_$${s}x$${s}@2x.png" >/dev/null; \
	  done; \
	  iconutil --convert icns --output "$(APP)/Contents/Resources/PrimeLink.icns" "$(ICONSET)"; \
	else \
	  echo "(no Resources/icon-source.pdf yet; skipping icon)"; \
	fi

# A shareable disk image. Note the app is ad-hoc signed, not notarised, so
# Gatekeeper on another Mac will refuse it until the quarantine flag is removed
# — the bundled README says how.
DMG     := Bundle/PrimeLink.dmg
STAGING := Bundle/dmg-staging

dmg: app
	$(RM) -r "$(STAGING)" "$(DMG)"
	mkdir -p "$(STAGING)"
	cp -R "$(APP)" "$(STAGING)/"
	ln -s /Applications "$(STAGING)/Applications"
	cp Packaging/dmg-readme.txt "$(STAGING)/Read me first.txt"
	hdiutil create -volname "PrimeLink" -srcfolder "$(STAGING)" \
	  -ov -format UDZO -fs HFS+ "$(DMG)"
	$(RM) -r "$(STAGING)"
	@echo ""
	@echo "-> $(DMG)"
	@shasum -a 256 "$(DMG)"

clean:
	swift package clean
	$(RM) -r "$(APP)" "$(ICONSET)" "$(STAGING)" "$(DMG)" "$(X86_SCRATCH)"
