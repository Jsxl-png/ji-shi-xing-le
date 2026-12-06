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
TWEAK_NAME = PengMotionWallpaper
PengMotionWallpaper_FILES = Tweak.xm
PengMotionWallpaper_CFLAGS = -fobjc-arc -Wno-deprecated-declarations
PengMotionWallpaper_FRAMEWORKS = UIKit Foundation AVFoundation QuartzCore ImageIO CoreMedia CoreGraphics
PengMotionWallpaper_LIBRARIES = sandy
include $(THEOS_MAKE_PATH)/tweak.mk
SUBPROJECTS += prefs
include $(THEOS_MAKE_PATH)/aggregate.mk

# Stage only reviewed support resources. The native Theos scheme applies the
# final rootless /var/jb prefix; RootHide keeps logical Library paths.
after-stage::
	mkdir -p "$(THEOS_STAGING_DIR)/Library/libSandy" "$(THEOS_STAGING_DIR)/Library/PreferenceLoader/Preferences"
	cp build-support/resources/Library/libSandy/PengMotionWallpaper_ReadOnly.plist "$(THEOS_STAGING_DIR)/Library/libSandy/"
	cp build-support/resources/Library/PreferenceLoader/Preferences/PengMotionWallpaperPrefs.plist "$(THEOS_STAGING_DIR)/Library/PreferenceLoader/Preferences/"
	chmod 0644 "$(THEOS_STAGING_DIR)/Library/libSandy/PengMotionWallpaper_ReadOnly.plist" "$(THEOS_STAGING_DIR)/Library/PreferenceLoader/Preferences/PengMotionWallpaperPrefs.plist"
	# The 512px storefront asset belongs outside the DEB, even if generated in Resources.
	rm -f "$(THEOS_STAGING_DIR)/Library/PreferenceBundles/PengMotionWallpaperPrefs.bundle/PengMotionWallpaper-icon.png"
