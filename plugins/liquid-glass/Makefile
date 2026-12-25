# Builds a standalone iOS dylib loadable by Valenced's native plugin loader.
# Requires Xcode command line tools + iPhoneOS SDK (and optionally ldid for rootless).
# Run on macOS: make package

PLUGIN_ID := liver.liquid-glass
VERSION := 1.0.0
TARGET := LiquidGlass

SDK := $(shell xcrun --sdk iphoneos --show-sdk-path 2>/dev/null)
CXX := $(shell xcrun --sdk iphoneos -f clang++ 2>/dev/null)
LD := $(shell xcrun --sdk iphoneos -f clang 2>/dev/null)

SOURCES := $(wildcard Sources/*.m Sources/*.mm)
FLAGS := -fobjc-arc -std=c++17 -arch arm64 -miphoneos-version-min=16.0 \
         -isysroot $(SDK) -O2 -Wall \
         -Wno-deprecated-declarations -Wno-unused-parameter
FRAMEWORKS := -framework Foundation -framework UIKit -framework QuartzCore -framework CoreGraphics

.PHONY: all package clean

all: $(TARGET).dylib

$(TARGET).dylib: $(SOURCES) $(wildcard Sources/*.h)
	@test -n "$(SDK)" || (echo "iPhoneOS SDK not found; install Xcode" && exit 1)
	$(CXX) $(FLAGS) $(SOURCES) -dynamiclib -undefined dynamic_lookup \
		-install_name @rpath/$(TARGET).dylib $(FRAMEWORKS) -o $@
	@if command -v ldid >/dev/null 2>&1; then ldid -S $@; fi

package: $(TARGET).dylib
	rm -f "$(PLUGIN_ID)@$(VERSION).zip"
	zip -q "$(PLUGIN_ID)@$(VERSION).zip" manifest.json $(TARGET).dylib

clean:
	rm -f $(TARGET).dylib "$(PLUGIN_ID)@$(VERSION).zip"
