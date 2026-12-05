ARCHS = arm64 arm64e
TARGET = iphone:clang:16.5:16.0
THEOS_PACKAGE_SCHEME = rootless
INSTALL_TARGET_PROCESSES = SpringBoard Preferences
include $(THEOS)/makefiles/common.mk
TWEAK_NAME = PengSwitch
PengSwitch_FILES = Tweak.xm
PengSwitch_CFLAGS = -fobjc-arc -Wno-deprecated-declarations
PengSwitch_FRAMEWORKS = UIKit Foundation QuartzCore ImageIO
include $(THEOS_MAKE_PATH)/tweak.mk
SUBPROJECTS += prefs
include $(THEOS_MAKE_PATH)/aggregate.mk
