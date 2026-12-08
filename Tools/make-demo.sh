#!/bin/bash
# Renders docs/demo.gif with the real snow engine (offscreen, scripted).
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build/obj
SRCS=$(ls Sources/*.swift | grep -v '/main.swift$')
swiftc -O -swift-version 5 $SRCS Tools/demo/main.swift -o build/obj/make-demo \
  -framework AppKit -framework SpriteKit -framework Metal
build/obj/make-demo docs/demo.gif
