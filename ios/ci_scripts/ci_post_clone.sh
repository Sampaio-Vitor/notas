#!/bin/sh
# Xcode Cloud: o Prumo.xcodeproj não fica no git; o XcodeGen gera a partir
# do project.yml antes do build.
set -e
cd "$CI_PRIMARY_REPOSITORY_PATH/ios"
brew install xcodegen
xcodegen generate
