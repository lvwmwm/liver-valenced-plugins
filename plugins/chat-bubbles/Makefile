PLUGIN_ID := liver.chat-bubbles
VERSION := 1.0.12
TARGET := plugin
THEOS ?= $(HOME)/theos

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
FLAGS := $(TARGET_FLAG) -isysroot $(SDK) -fobjc-arc -fblocks -O2 -Wall -Wno-deprecated-declarations -Wno-unused-parameter -IHeaders -DCHAT_BUBBLES_VERSION='@"$(VERSION)"'

.PHONY: all package clean

all: $(TARGET).dylib

$(TARGET).dylib: Sources/CBPlugin.mm Headers/CBBridge.h
	$(CXX) $(FLAGS) -dynamiclib -undefined dynamic_lookup \
		-install_name @rpath/$(TARGET).dylib -Xlinker -rpath -Xlinker /var/jb/usr/lib \
		-framework Foundation -framework UIKit -framework QuartzCore -framework CoreGraphics \
		-o $@ $<
	@if [ -n "$(LDID)" ] && [ -x "$(LDID)" ]; then $(LDID) -S $@; fi

package: $(TARGET).dylib
	rm -f "$(PLUGIN_ID)@$(VERSION).zip"
	zip -q "$(PLUGIN_ID)@$(VERSION).zip" manifest.json index.js $(TARGET).dylib

clean:
	rm -f $(TARGET).dylib "$(PLUGIN_ID)@$(VERSION).zip"
