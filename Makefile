.PHONY: run demo build test bundle install uninstall icon clean

APP := Portzilla.app
INSTALLED := /Applications/$(APP)
# "-" signs for this Mac only. Set it to a Developer ID to share the app.
SIGN_WITH ?= -

run:
	swift run Portzilla

demo:
	swift run Portzilla --demo

build:
	swift build -c release

test:
	swift test

bundle: build
	rm -rf $(APP)
	mkdir -p $(APP)/Contents/MacOS $(APP)/Contents/Resources
	cp "$$(swift build -c release --show-bin-path)/Portzilla" $(APP)/Contents/MacOS/
	cp Resources/Info.plist $(APP)/Contents/
	cp Resources/AppIcon.icns $(APP)/Contents/Resources/
	codesign --force --options runtime --sign "$(SIGN_WITH)" $(APP)

# Installs the app, starts it, and sets it to open at login.
install: bundle
	-pkill -x Portzilla && sleep 1
	rm -rf $(INSTALLED)
	cp -R $(APP) $(INSTALLED)
	open $(INSTALLED) --args --open-at-login

# Turn off "Open at login" in Portzilla's settings first.
uninstall:
	-pkill -x Portzilla
	rm -rf $(INSTALLED)

icon:
	swift scripts/make-icon.swift .build/AppIcon.iconset
	iconutil -c icns .build/AppIcon.iconset -o Resources/AppIcon.icns

clean:
	rm -rf .build $(APP)
