APP ?= build/IPS Lichtpult.app
FLAGS := -Wall -Wextra -Werror -Wno-unused-parameter -fobjc-arc -mmacosx-version-min=13.0
FRAMEWORKS := -framework Cocoa -framework QuartzCore -framework IOKit -framework Network -framework CFNetwork
DESK_SOURCES := TikFinityPreview.m ConnectStream.m StreamReceiver.m DeskSession.m Controller.m USB.c
MAC_PKG := build/release/IPS-Lichtpult-1.2-macOS.pkg
MAC_ARCHS := -arch arm64 -arch x86_64

all:
	mkdir -p "$(APP)/Contents/MacOS" "$(APP)/Contents/Resources/lichtpult"
	xcrun clang $(FLAGS) $(MAC_ARCHS) -O2 Panel.m $(DESK_SOURCES) $(FRAMEWORKS) -o "$(APP)/Contents/MacOS/IPSLichtpult"
	cp Info.plist "$(APP)/Contents/"
	cp LICENSE NOTICE THIRD-PARTY-LICENSES.txt "$(APP)/Contents/Resources/"
	cp docs/Kurzanleitung.pdf assets/MiniSpiderFX.icns "$(APP)/Contents/Resources/"
	cp assets/lichtpult/*.png "$(APP)/Contents/Resources/lichtpult/"
	codesign --force --sign - "$(APP)"

package: all
	scripts/package-mac.sh "$(APP)" "$(MAC_PKG)"

test:
	mkdir -p build
	xcrun clang $(FLAGS) Test.m Controller.m USB.c -framework Foundation -o build/tests
	./build/tests
	xcrun clang $(FLAGS) PanelTest.m $(DESK_SOURCES) $(FRAMEWORKS) -o build/panel-tests
	./build/panel-tests

test-desk: package
	xcrun clang $(FLAGS) DeskIntegrationTest.m $(DESK_SOURCES) $(FRAMEWORKS) -o build/desk-test
	@set -eu; dst=$$(mktemp -d); trap 'rm -rf "$$dst"' EXIT; \
	pkgutil --expand-full "$(MAC_PKG)" "$$dst/pkg"; app="$$dst/pkg/Application.pkg/Payload/$$(basename "$(APP)")"; \
	codesign --verify --strict "$$app"; mkdir "$$dst/home"; \
	env HOME="$$dst/home" PATH=/usr/bin:/bin ./build/desk-test "$$app/Contents/Resources/lichtpult" "$$dst"; \
	env HOME="$$dst/home" PATH=/usr/bin:/bin ./build/desk-test "$$app/Contents/Resources/lichtpult" "$$dst" restart

.PHONY: all package test test-desk

test-stream:
	mkdir -p build
	xcrun clang $(FLAGS) StreamTest.m StreamReceiver.m Controller.m USB.c -framework Foundation -framework Network -framework CFNetwork -o build/stream-test
	./build/stream-test
.PHONY: test-stream

build/preview-test: PreviewTest.m ConnectStream.m TikFinityPreview.m StreamReceiver.m Controller.m USB.c Engine.h
	mkdir -p build
	xcrun clang $(FLAGS) PreviewTest.m ConnectStream.m TikFinityPreview.m StreamReceiver.m Controller.m USB.c $(FRAMEWORKS) -o $@

test-preview: build/preview-test
	./build/preview-test
.PHONY: test-preview

build/mac-startup-test: MacStartupTest.m Panel.m $(DESK_SOURCES) Engine.h USBProfiles.h
	mkdir -p build
	xcrun clang $(FLAGS) $(MAC_ARCHS) MacStartupTest.m $(DESK_SOURCES) $(FRAMEWORKS) -o $@

# Launch the panel with mock devices and the packaged artwork in a disposable home.
test-mac-startup: build/mac-startup-test
	@set -eu; dst=$$(mktemp -d); trap 'rm -rf "$$dst"' EXIT; \
	pkgutil --expand-full "$(MAC_PKG)" "$$dst/pkg"; \
	app="$$dst/pkg/Application.pkg/Payload/IPS Lichtpult.app"; \
	codesign --verify --strict --all-architectures "$$app"; \
	cp build/mac-startup-test "$$app/Contents/MacOS/IPSLichtpult"; \
	codesign --force --sign - "$$app"; mkdir "$$dst/home"; \
	env HOME="$$dst/home" CFFIXED_USER_HOME="$$dst/home" "$$app/Contents/MacOS/IPSLichtpult" "$$dst/home"
.PHONY: test-mac-startup
