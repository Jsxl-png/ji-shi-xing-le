ARCHS = arm64 arm64e
TARGET = iphone:clang:latest:15.0
THEOS_PACKAGE_SCHEME = rootless
INSTALL_TARGET_PROCESSES = SpringBoard

include $(THEOS)/makefiles/common.mk
TWEAK_NAME = PengIslandDance
PengIslandDance_FILES = Tweak.xm
PengIslandDance_CFLAGS = -fobjc-arc -Wall
PengIslandDance_FRAMEWORKS = UIKit Foundation QuartzCore ImageIO CoreGraphics
include $(THEOS_MAKE_PATH)/tweak.mk
SUBPROJECTS += prefs
include $(THEOS_MAKE_PATH)/aggregate.mk
