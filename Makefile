# Vidar Editor

.PHONY: app run test verify clean

CONTENTS := dist/Vidar Editor.app/Contents

app:
	./build-app.sh

run:
	./run.sh

test:
	swift test

verify: app
	/usr/bin/plutil -lint "$(CONTENTS)/Info.plist"
	cmp Resources/Info.plist "$(CONTENTS)/Info.plist"
	test -x "$(CONTENTS)/MacOS/VidarEditor"
	test -s "$(CONTENTS)/Resources/AppIcon.icns"
	/usr/bin/codesign --verify --deep --strict --verbose=2 "dist/Vidar Editor.app"
	swift test

clean:
	rm -rf .build dist
