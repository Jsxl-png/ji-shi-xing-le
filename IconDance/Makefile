ARCHS = arm64 arm64e
TARGET = iphone:clang:16.5:15.0
THEOS_PACKAGE_SCHEME ?= rootless
ifneq ($(words $(THEOS_PACKAGE_SCHEME)),1)
$(error Exactly one native package scheme is required)
endif
ifeq ($(filter rootless roothide,$(THEOS_PACKAGE_SCHEME)),)
$(error Only rootless or roothide is supported)
endif
export THEOS_PACKAGE_SCHEME
INSTALL_TARGET_PROCESSES = SpringBoard Preferences
include $(THEOS)/makefiles/common.mk
TWEAK_NAME = IconDance
IconDance_FILES = Tweak.xm
IconDance_CFLAGS = -fobjc-arc -Wall -Wextra -Wno-deprecated-declarations
IconDance_FRAMEWORKS = UIKit Foundation QuartzCore CoreFoundation
ifeq ($(THEOS_PACKAGE_SCHEME),roothide)
IconDance_LIBRARIES = roothide
endif
include $(THEOS_MAKE_PATH)/tweak.mk
SUBPROJECTS += prefs
include $(THEOS_MAKE_PATH)/aggregate.mk

after-stage::
	mkdir -p "$(THEOS_STAGING_DIR)/Library/PreferenceLoader/Preferences"
	python3 build-support/prepare_entry.py "$(THEOS_STAGING_DIR)/Library/PreferenceLoader/Preferences/IDPrefs.plist"
	chmod 0644 "$(THEOS_STAGING_DIR)/Library/PreferenceLoader/Preferences/IDPrefs.plist"
