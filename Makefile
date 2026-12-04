# Export to the preferences subproject so both binaries use the same SDK,
# architectures and rootless install-name/rpath handling.
export ARCHS = arm64 arm64e
export TARGET = iphone:clang:16.5:15.0
INSTALL_TARGET_PROCESSES = SpringBoard
export THEOS_PACKAGE_SCHEME = rootless
include $(THEOS)/makefiles/common.mk
TWEAK_NAME = PengMagnifier
PengMagnifier_FILES = Magnifier.m
PengMagnifier_CFLAGS = -fobjc-arc
PengMagnifier_FRAMEWORKS = UIKit QuartzCore
include $(THEOS_MAKE_PATH)/tweak.mk
SUBPROJECTS += prefs
include $(THEOS_MAKE_PATH)/aggregate.mk
