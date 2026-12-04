ARCHS = arm64 arm64e
TARGET = iphone:clang:latest:15.0
INSTALL_TARGET_PROCESSES = SpringBoard
THEOS_PACKAGE_SCHEME = rootless
include $(THEOS)/makefiles/common.mk
TWEAK_NAME = PengMagnifier
PengMagnifier_FILES = Magnifier.m
PengMagnifier_CFLAGS = -fobjc-arc
PengMagnifier_FRAMEWORKS = UIKit QuartzCore
include $(THEOS_MAKE_PATH)/tweak.mk
SUBPROJECTS += prefs
include $(THEOS_MAKE_PATH)/aggregate.mk
