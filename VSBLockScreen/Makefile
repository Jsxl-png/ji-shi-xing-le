# Native Xcode only. Do not substitute a Linux/raw2 arm64e toolchain.
TARGET := iphone:clang:16.5:15.0
THEOS_PACKAGE_SCHEME ?= rootless
ifeq ($(THEOS_PACKAGE_SCHEME),rootless)
ARCHS := arm64 arm64e
else ifeq ($(THEOS_PACKAGE_SCHEME),roothide)
ARCHS := arm64e
else
$(error Supported schemes: rootless or roothide)
endif

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = VSBLockScreen
VSBLockScreen_FILES = Tweak.x
VSBLockScreen_CFLAGS = -fobjc-arc
VSBLockScreen_FRAMEWORKS = UIKit AVFoundation CoreMedia QuartzCore
ifeq ($(THEOS_PACKAGE_SCHEME),roothide)
VSBLockScreen_LDFLAGS += -lroothide
endif

include $(THEOS_MAKE_PATH)/tweak.mk
SUBPROJECTS += prefs
include $(THEOS_MAKE_PATH)/aggregate.mk

# Only enrich dependencies; the native scheme, never this script, sets architecture.
before-package::
	python3 tools/prepare_control.py "$(THEOS_STAGING_DIR)/DEBIAN/control" "$(THEOS_PACKAGE_SCHEME)"
