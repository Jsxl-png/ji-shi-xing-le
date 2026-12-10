TARGET := iphone:clang:16.5:15.0
ARCHS = arm64 arm64e
THEOS_PACKAGE_SCHEME ?= rootless
ifeq ($(filter $(THEOS_PACKAGE_SCHEME),rootless roothide),)
$(error Only native rootless or native roothide is supported)
endif
include $(THEOS)/makefiles/common.mk
TWEAK_NAME = LockScreenBG
LockScreenBG_FILES = src/Tweak.xm
LockScreenBG_CFLAGS = -fobjc-arc -Wno-deprecated-declarations
LockScreenBG_CCFLAGS = -std=c++17
LockScreenBG_FRAMEWORKS = UIKit Foundation AVFoundation CoreMedia CoreVideo CoreImage ImageIO QuartzCore
ifeq ($(THEOS_PACKAGE_SCHEME),roothide)
LockScreenBG_CFLAGS += -DLSBG_NATIVE_ROOTHIDE=1
LockScreenBG_LDFLAGS += -lroothide
endif
include $(THEOS_MAKE_PATH)/tweak.mk
SUBPROJECTS += prefs
include $(THEOS_MAKE_PATH)/aggregate.mk
