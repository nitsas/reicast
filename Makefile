.PHONY: build test app dmg install run clean audit

build:
	swift build

test:
	swift test

app:
	./scripts/build-app.sh

dmg: app
	./scripts/build-dmg.sh

install: app
	rm -rf "/Applications/Reicast.app"
	cp -R "dist/Reicast.app" "/Applications/Reicast.app"
	@echo "Installed /Applications/Reicast.app"

run: app
	open "dist/Reicast.app"

audit: app
	@echo "Checking dist/Reicast.app/Contents/MacOS/Reicast for clipboard, event-tap, accessibility, or network symbols..."
	@! nm -arch all "dist/Reicast.app/Contents/MacOS/Reicast" | grep -E "NSPasteboard|CGEventTap|AXIsProcessTrusted|addGlobalMonitorForEvents|IOHIDManager|URLSession"
	@echo "✅ Audit passed: zero clipboard, keystroke-monitoring, accessibility, or network symbols present."

clean:
	swift package clean
	rm -rf dist
