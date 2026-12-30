# SPDX-License-Identifier: BSD-3-Clause

.PHONY: all test
all:
	./build.sh

test:
	mkdir -p build
	swiftc Sources/Localization.swift Sources/Models.swift Tests/GfxClock.swift -o build/test-gfx-clock
	./build/test-gfx-clock
