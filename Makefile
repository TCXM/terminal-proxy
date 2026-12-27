.PHONY: build test dmg
build:
	bash build.sh

test:
	mkdir -p build
	swiftc -swift-version 5 Shared.swift Routing.swift Tests.swift -o build/route-tests
	build/route-tests

dmg: build
	bash package.sh
