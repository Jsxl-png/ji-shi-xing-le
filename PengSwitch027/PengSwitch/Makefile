ARCHS = arm64 arm64e
TARGET = iphone:clang:16.5:15.0
THEOS_PACKAGE_SCHEME ?= rootless
ifneq ($(words $(THEOS_PACKAGE_SCHEME)),1)
$(error THEOS_PACKAGE_SCHEME must be exactly rootless or roothide)
endif
ifeq ($(filter rootless roothide,$(THEOS_PACKAGE_SCHEME)),)
$(error THEOS_PACKAGE_SCHEME must be exactly rootless or roothide)
endif
export THEOS_PACKAGE_SCHEME
INSTALL_TARGET_PROCESSES = SpringBoard Preferences
include $(THEOS)/makefiles/common.mk
TWEAK_NAME = PengSwitchCore
PengSwitchCore_FILES = Tweak.xm
PengSwitchCore_CFLAGS = -fobjc-arc -Wno-deprecated-declarations
PengSwitchCore_FRAMEWORKS = UIKit Foundation QuartzCore ImageIO
PengSwitchCore_LIBRARIES = sandy
include $(THEOS_MAKE_PATH)/tweak.mk
SUBPROJECTS += prefs
include $(THEOS_MAKE_PATH)/aggregate.mk
