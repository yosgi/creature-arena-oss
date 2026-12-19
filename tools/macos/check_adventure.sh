#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
mkdir -p build/macos/qa
cp tools/macos/controller.js build/macos/qa/
sed -e '/^application.run()/i\
verifyHome(delegate)
' -e 's/cfg.websiteDataStore = .default()/cfg.websiteDataStore = .nonPersistent()/' tools/macos/Adventure.swift > build/macos/qa/main.swift
cd build/macos/qa
xcrun swiftc main.swift ../../../tools/macos/{Controllers,check_adventure}.swift -o check-adventure
./check-adventure
