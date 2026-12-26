APP_NAME := ieum
DISPLAY_NAME := 이음
VERSION := 1.6.0
SIGN_IDENTITY ?= -
ENTITLEMENTS := entitlements.plist
NOTARY_PROFILE ?=
ifeq ($(SIGN_IDENTITY),-)
CODESIGN_APP_FLAGS := --force --deep --sign -
else
CODESIGN_APP_FLAGS := --force --options runtime --timestamp --entitlements "$(ENTITLEMENTS)" --sign "$(SIGN_IDENTITY)"
endif
DMG_VOLUME_NAME ?= 이음
DMG_WINDOW_X ?= 200
DMG_WINDOW_Y ?= 300
DMG_WINDOW_WIDTH ?= 540
DMG_WINDOW_HEIGHT ?= 380
DMG_ICON_SIZE ?= 80
DMG_APP_X ?= 140
DMG_APP_Y ?= 220
DMG_APPLICATIONS_X ?= 390
DMG_APPLICATIONS_Y ?= 220

BUILD_DIR_ARM := .build/arm64/release
BUILD_DIR_INTEL := .build/x86_64/release
APP_DIR_ARM := build/arm64/$(DISPLAY_NAME).app
APP_DIR_INTEL := build/intel/$(DISPLAY_NAME).app

DMG_FILE_INTEL := build/$(APP_NAME)-v$(VERSION)-macOS-intel.dmg
DMG_FILE_ARM := build/$(APP_NAME)-v$(VERSION)-macOS-ARM.dmg

ICONSET_SRC := build/icon.iconset
ICONSET_TMP := build/generated.iconset
ICON_ICNS := build/icon.icns
ICON_TIFF := build/icon.tiff
ICON_SOURCE := $(ICONSET_SRC)/icon.png
DMG_DIR := build/dmg
DMG_BG_1X ?= build/bg.png
DMG_BG_2X ?= build/bg@2x.png

.PHONY: all build build-arm build-intel icon force-icon app app-arm app-intel dmg dmg-arm dmg-intel notarize notarize-arm notarize-intel run clean

all: dmg

build: build-arm build-intel

build-arm:
	swift build -c release --arch arm64 --build-path .build/arm64

build-intel:
	swift build -c release --arch x86_64 --build-path .build/x86_64

icon:
	test -s "$(ICON_ICNS)" || $(MAKE) force-icon

force-icon:
	rm -f "$(ICON_ICNS)"
	sips -s format tiff "$(ICON_SOURCE)" --out "$(ICON_TIFF)"
	sleep 3
	tiff2icns "$(ICON_TIFF)" "$(ICON_ICNS)"
	test -s "$(ICON_ICNS)" || (sleep 2 && rm -f "$(ICON_ICNS)" && tiff2icns "$(ICON_TIFF)" "$(ICON_ICNS)")
	test -s "$(ICON_ICNS)"

app: app-arm app-intel
	mkdir -p .build/release
	rm -rf ".build/release/$(DISPLAY_NAME).app" ".build/release/$(APP_NAME).app"
	cp -R "$(APP_DIR_ARM)" ".build/release/$(DISPLAY_NAME).app"
	cp -R "$(APP_DIR_ARM)" ".build/release/$(APP_NAME).app"

app-arm: build-arm icon
	rm -rf "$(APP_DIR_ARM)"
	mkdir -p "$(APP_DIR_ARM)/Contents/MacOS"
	mkdir -p "$(APP_DIR_ARM)/Contents/Resources"
	cp Info.plist "$(APP_DIR_ARM)/Contents/Info.plist"
	cp "$(BUILD_DIR_ARM)/$(APP_NAME)" "$(APP_DIR_ARM)/Contents/MacOS/$(APP_NAME)"
	cp -R "$(BUILD_DIR_ARM)/$(APP_NAME)_$(APP_NAME).bundle" "$(APP_DIR_ARM)/Contents/Resources/"
	cp -R icons "$(APP_DIR_ARM)/Contents/Resources/icons"
	cp "$(ICON_ICNS)" "$(APP_DIR_ARM)/Contents/Resources/icon.icns"
	find "$(APP_DIR_ARM)" -name '.DS_Store' -delete
	xattr -cr "$(APP_DIR_ARM)"
	codesign $(CODESIGN_APP_FLAGS) "$(APP_DIR_ARM)"

app-intel: build-intel icon
	rm -rf "$(APP_DIR_INTEL)"
	mkdir -p "$(APP_DIR_INTEL)/Contents/MacOS"
	mkdir -p "$(APP_DIR_INTEL)/Contents/Resources"
	cp Info.plist "$(APP_DIR_INTEL)/Contents/Info.plist"
	cp "$(BUILD_DIR_INTEL)/$(APP_NAME)" "$(APP_DIR_INTEL)/Contents/MacOS/$(APP_NAME)"
	cp -R "$(BUILD_DIR_INTEL)/$(APP_NAME)_$(APP_NAME).bundle" "$(APP_DIR_INTEL)/Contents/Resources/"
	cp -R icons "$(APP_DIR_INTEL)/Contents/Resources/icons"
	cp "$(ICON_ICNS)" "$(APP_DIR_INTEL)/Contents/Resources/icon.icns"
	find "$(APP_DIR_INTEL)" -name '.DS_Store' -delete
	xattr -cr "$(APP_DIR_INTEL)"
	codesign $(CODESIGN_APP_FLAGS) "$(APP_DIR_INTEL)"

dmg: dmg-intel dmg-arm

dmg-intel: app-intel
	-hdiutil detach "/Volumes/$(DMG_VOLUME_NAME)" >/dev/null 2>&1 || true
	rm -rf "$(DMG_FILE_INTEL)"
	DMG_APP_PATH="$(APP_DIR_INTEL)" \
	DMG_BG_PATH="$(DMG_BG_2X)" \
	DMG_VOLUME_NAME="$(DMG_VOLUME_NAME)" \
	DMG_DISPLAY_NAME="$(DISPLAY_NAME).app" \
	DMG_WINDOW_X="$(DMG_WINDOW_X)" \
	DMG_WINDOW_Y="$(DMG_WINDOW_Y)" \
	DMG_WINDOW_W="$(DMG_WINDOW_WIDTH)" \
	DMG_WINDOW_H="$(DMG_WINDOW_HEIGHT)" \
	DMG_ICON_SIZE="$(DMG_ICON_SIZE)" \
	DMG_APP_X="$(DMG_APP_X)" \
	DMG_APP_Y="$(DMG_APP_Y)" \
	DMG_APPS_X="$(DMG_APPLICATIONS_X)" \
	DMG_APPS_Y="$(DMG_APPLICATIONS_Y)" \
	python3 -m dmgbuild -s scripts/dmgbuild-settings.py "$(DMG_VOLUME_NAME)" "$(DMG_FILE_INTEL)"
	-hdiutil detach "/Volumes/$(DMG_VOLUME_NAME)" >/dev/null 2>&1 || true
ifneq ($(SIGN_IDENTITY),-)
	codesign --force --timestamp --sign "$(SIGN_IDENTITY)" "$(DMG_FILE_INTEL)"
endif

dmg-arm: app-arm
	-hdiutil detach "/Volumes/$(DMG_VOLUME_NAME)" >/dev/null 2>&1 || true
	rm -rf "$(DMG_FILE_ARM)"
	DMG_APP_PATH="$(APP_DIR_ARM)" \
	DMG_BG_PATH="$(DMG_BG_2X)" \
	DMG_VOLUME_NAME="$(DMG_VOLUME_NAME)" \
	DMG_DISPLAY_NAME="$(DISPLAY_NAME).app" \
	DMG_WINDOW_X="$(DMG_WINDOW_X)" \
	DMG_WINDOW_Y="$(DMG_WINDOW_Y)" \
	DMG_WINDOW_W="$(DMG_WINDOW_WIDTH)" \
	DMG_WINDOW_H="$(DMG_WINDOW_HEIGHT)" \
	DMG_ICON_SIZE="$(DMG_ICON_SIZE)" \
	DMG_APP_X="$(DMG_APP_X)" \
	DMG_APP_Y="$(DMG_APP_Y)" \
	DMG_APPS_X="$(DMG_APPLICATIONS_X)" \
	DMG_APPS_Y="$(DMG_APPLICATIONS_Y)" \
	python3 -m dmgbuild -s scripts/dmgbuild-settings.py "$(DMG_VOLUME_NAME)" "$(DMG_FILE_ARM)"
	-hdiutil detach "/Volumes/$(DMG_VOLUME_NAME)" >/dev/null 2>&1 || true
ifneq ($(SIGN_IDENTITY),-)
	codesign --force --timestamp --sign "$(SIGN_IDENTITY)" "$(DMG_FILE_ARM)"
endif

notarize: notarize-intel notarize-arm

notarize-intel: dmg-intel
	@test -n "$(NOTARY_PROFILE)" || (echo "NOTARY_PROFILE is required" && exit 1)
	xcrun notarytool submit "$(DMG_FILE_INTEL)" --keychain-profile "$(NOTARY_PROFILE)" --wait
	xcrun stapler staple "$(DMG_FILE_INTEL)"
	xcrun stapler validate "$(DMG_FILE_INTEL)"

notarize-arm: dmg-arm
	@test -n "$(NOTARY_PROFILE)" || (echo "NOTARY_PROFILE is required" && exit 1)
	xcrun notarytool submit "$(DMG_FILE_ARM)" --keychain-profile "$(NOTARY_PROFILE)" --wait
	xcrun stapler staple "$(DMG_FILE_ARM)"
	xcrun stapler validate "$(DMG_FILE_ARM)"

run: app-arm
	open "$(APP_DIR_ARM)"

clean:
	rm -rf .build "$(ICONSET_TMP)" "$(ICON_TIFF)" "$(DMG_DIR)" build/arm64 build/intel build/*.dmg
