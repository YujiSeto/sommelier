SHELL := /bin/bash
ROOT := $(CURDIR)

# Keep SwiftPM's caches inside the checkout so the build works in sandboxed
# environments and never litters ~/Library.
SWIFT_ENV := TMPDIR=$(ROOT)/.tmp \
	CLANG_MODULE_CACHE_PATH=$(ROOT)/.build/clang-cache \
	SWIFT_MODULE_CACHE_PATH=$(ROOT)/.build/swift-cache
SWIFT_FLAGS := --disable-sandbox --cache-path .build/spm-cache --config-path .build/spm-config

.PHONY: help build release app test recipes doctor icon clean

help:
	@echo "Sommelier"
	@echo ""
	@echo "  make build     Debug build (CLI + app + tests)"
	@echo "  make release   Release build"
	@echo "  make app       Build dist/Sommelier.app and the zip"
	@echo "  make test      Run the offline test suite"
	@echo "  make recipes   Validate every bundled recipe"
	@echo "  make doctor    Run the host diagnostic"
	@echo "  make icon      Regenerate packaging/AppIcon.icns"
	@echo "  make clean     Remove build products"

build:
	@mkdir -p .tmp
	$(SWIFT_ENV) swift build $(SWIFT_FLAGS)

release:
	@mkdir -p .tmp
	$(SWIFT_ENV) swift build -c release $(SWIFT_FLAGS)

app:
	./scripts/build-app.sh release

test:
	@mkdir -p .tmp
	$(SWIFT_ENV) swift run $(SWIFT_FLAGS) sommelier-tests

recipes:
	@mkdir -p .tmp
	$(SWIFT_ENV) swift build $(SWIFT_FLAGS)
	./.build/debug/sommelier recipes validate Resources/recipes/*.json

doctor:
	@mkdir -p .tmp
	$(SWIFT_ENV) swift build $(SWIFT_FLAGS)
	./.build/debug/sommelier doctor

icon:
	$(SWIFT_ENV) swift scripts/make-icon.swift
	iconutil -c icns packaging/AppIcon.iconset -o packaging/AppIcon.icns

clean:
	rm -rf .build dist .tmp
