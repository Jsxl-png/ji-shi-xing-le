include $(THEOS)/makefiles/common.mk
BUNDLE_NAME := PengVideoWallpapersPrefs
PengVideoWallpapersPrefs_FILES := PVWRootController.m PVWMediaControllers.m PVWMediaStore.m ../Shared/PVWShared.m
PengVideoWallpapersPrefs_CFLAGS := -fobjc-arc -fmodules -Wall -Wextra -I$(THEOS_PROJECT_DIR)/../Shared
PengVideoWallpapersPrefs_FRAMEWORKS := UIKit Foundation AVFoundation AVKit Photos PhotosUI UniformTypeIdentifiers ImageIO CoreGraphics QuartzCore
PengVideoWallpapersPrefs_PRIVATE_FRAMEWORKS := Preferences
PengVideoWallpapersPrefs_INSTALL_PATH := /Library/PreferenceBundles
PengVideoWallpapersPrefs_RESOURCE_DIRS := Resources
include $(THEOS_MAKE_PATH)/bundle.mk
