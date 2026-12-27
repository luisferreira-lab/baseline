APP_NAME := Baseline
BUNDLE_ID := local.luis.baseline
SIGN_ID ?= Bordas Local Signing
APP := build/$(APP_NAME).app
DEST := $(HOME)/Applications
SOURCES := $(wildcard Sources/*.swift Shared/*.swift)

.DEFAULT_GOAL := check
.PHONY: check app install run xcode clean

build/$(APP_NAME): $(SOURCES)
	mkdir -p build
	xcrun swiftc -O -swift-version 5 -parse-as-library \
		-target "$$(uname -m)-apple-macos14.0" $(SOURCES) -o $@

check: build/$(APP_NAME)
	build/$(APP_NAME) --check

app: build/$(APP_NAME)
	mkdir -p $(APP)/Contents/MacOS $(APP)/Contents/Resources
	cp build/$(APP_NAME) $(APP)/Contents/MacOS/$(APP_NAME)
	cp Resources/Info.plist $(APP)/Contents/Info.plist
	cp Resources/claude-usage.sh $(APP)/Contents/Resources/claude-usage.sh
	chmod +x $(APP)/Contents/Resources/claude-usage.sh
	cp Resources/AppIcon.icns $(APP)/Contents/Resources/AppIcon.icns
	cp -R Resources/en.lproj Resources/pt-BR.lproj $(APP)/Contents/Resources/
	@if security find-identity -p codesigning | grep -q "$(SIGN_ID)"; then \
		codesign --force --sign "$(SIGN_ID)" --identifier $(BUNDLE_ID) $(APP); \
	else \
		echo "warning: signing identity '$(SIGN_ID)' not found; signing ad-hoc."; \
		echo "warning: Calendar and Automation must be allowed again after every build."; \
		echo "warning: see README (Stable signing identity) or pass SIGN_ID=..."; \
		codesign --force --sign - --identifier $(BUNDLE_ID) $(APP); \
	fi

install: app
	@pkill -x $(APP_NAME) 2>/dev/null && sleep 0.5 || true
	mkdir -p "$(DEST)"
	rm -rf "$(DEST)/$(APP_NAME).app"
	ditto $(APP) "$(DEST)/$(APP_NAME).app"

run: install
	open "$(DEST)/$(APP_NAME).app"

# Versão completa, com widgets do macOS e Atalhos. Precisa do Xcode e do XcodeGen.
xcode: check
	bash tools/install-xcode.sh

clean:
	rm -rf build
