# Markdown Editor 1.5

.PHONY: app run test clean

app:
	./build-app.sh

run:
	./run.sh

test:
	swift test

clean:
	rm -rf .build dist
