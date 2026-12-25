# Builds a Valenced iOS native plugin dylib.
# Preferred: Theos Linux toolchain + iPhoneOS16.5 SDK (matches valenced.api.themes).
# Fallback: Xcode iPhoneOS SDK on macOS.

PLUGIN_ID := liver.liquid-glass
VERSION := 2.0.0
TARGET := LiquidGlass
THEOS ?= $(HOME)/theos

SOURCES := $(wildcard Sources/*.m Sources/*.mm)
HEADERS := $(wildcard Sources/*.h Headers/*.h)
OBJECTS := $(patsubst Sources/%,build/%.o,$(SOURCES))

ifneq ($(wildcard $(THEOS)/toolchain/linux/iphone/bin/clang++),)
CXX := $(THEOS)/toolchain/linux/iphone/bin/clang++
SDK := $(THEOS)/sdks/iPhoneOS16.5.sdk
TARGET_FLAG := -target arm64-apple-ios14.0
else
CXX := $(shell xcrun --sdk iphoneos -f clang++ 2>/dev/null)
SDK := $(shell xcrun --sdk iphoneos --show-sdk-path 2>/dev/null)
TARGET_FLAG := -arch arm64 -miphoneos-version-min=14.0
endif

LDID := $(firstword $(wildcard $(THEOS)/bin/ldid) $(shell command -v ldid 2>/dev/null))
FLAGS := $(TARGET_FLAG) -isysroot $(SDK) -fobjc-arc -fblocks -O2 -Wall \
         -Wno-deprecated-declarations -Wno-unused-parameter -IHeaders -ISources

.PHONY: all package clean

all: $(TARGET).dylib

build/%.o: Sources/% $(HEADERS)
	@mkdir -p build
	$(CXX) $(FLAGS) -c $< -o $@

$(TARGET).dylib: $(OBJECTS)
	@test -n "$(SDK)" || (echo "No iOS SDK found; install Theos with iPhoneOS16.5.sdk or Xcode" && exit 1)
	$(CXX) $(FLAGS) -dynamiclib -undefined dynamic_lookup \
		-install_name @rpath/$(TARGET).dylib -Xlinker -rpath -Xlinker /var/jb/usr/lib \
		-framework Foundation -framework UIKit -framework QuartzCore -framework CoreGraphics \
		-o $@ $(OBJECTS)
	@if [ -n "$(LDID)" ] && [ -x "$(LDID)" ]; then $(LDID) -S $@; fi

package: $(TARGET).dylib
	rm -f "$(PLUGIN_ID)@$(VERSION).zip"
	zip -q "$(PLUGIN_ID)@$(VERSION).zip" manifest.json $(TARGET).dylib

clean:
	rm -rf build $(TARGET).dylib "$(PLUGIN_ID)@$(VERSION).zip"
