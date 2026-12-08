export TARGET := iphone:clang:16.5:15.0
export ARCHS := arm64 arm64e
THEOS_PACKAGE_SCHEME ?= rootless
ifneq ($(filter $(THEOS_PACKAGE_SCHEME),rootless roothide),$(THEOS_PACKAGE_SCHEME))
$(error Only genuine native rootless or roothide builds are supported)
endif
ifeq ($(THEOS_PACKAGE_SCHEME),)
$(error THEOS_PACKAGE_SCHEME must not be empty)
endif
INSTALL_TARGET_PROCESSES := SpringBoard
include $(THEOS)/makefiles/common.mk
TWEAK_NAME := PengVideoWallpapers
PengVideoWallpapers_FILES := Runtime/Tweak.xm Shared/PVWShared.m
PengVideoWallpapers_CFLAGS := -fobjc-arc -fmodules -Wall -Wextra -I$(THEOS_PROJECT_DIR)/Shared
PengVideoWallpapers_FRAMEWORKS := UIKit Foundation AVFoundation ImageIO CoreGraphics QuartzCore
include $(THEOS_MAKE_PATH)/tweak.mk
SUBPROJECTS += Preferences
include $(THEOS_MAKE_PATH)/aggregate.mk

# Source-only checkouts do not track the deterministic PNG resource.
# Generate before compilation/staging; never alter generator output or skip checks.
.PHONY: before-all
before-all::
	python3 -B "$(THEOS_PROJECT_DIR)/build-support/generate_icon.py"
	python3 -B "$(THEOS_PROJECT_DIR)/build-support/generate_icon.py" --check
