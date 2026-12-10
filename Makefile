.PHONY: build run test snapshots icon clean install

build:
	./build.sh

run: build
	open dist/Islafy.app

test:
	swift run Islafy --self-test

probe:
	swift run Islafy --probe

snapshots: build
	dist/Islafy.app/Contents/MacOS/Islafy --snapshot docs

icon:
	./Scripts/make-icon.sh

install: build
	mkdir -p "$(HOME)/Applications"
	rm -rf "$(HOME)/Applications/Islafy.app"
	cp -R dist/Islafy.app "$(HOME)/Applications/Islafy.app"
	@echo "Installed to $(HOME)/Applications/Islafy.app"

clean:
	rm -rf .build dist
