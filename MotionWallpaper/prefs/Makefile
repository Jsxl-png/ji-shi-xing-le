ARCHS = arm64 arm64e
TARGET = iphone:clang:16.5:15.0
THEOS_PACKAGE_SCHEME ?= rootless
include $(THEOS)/makefiles/common.mk
BUNDLE_NAME = PengMotionWallpaperPrefs
PengMotionWallpaperPrefs_FILES = PMPrefsController.m PMStore.m
PengMotionWallpaperPrefs_CFLAGS = -fobjc-arc -Wall -Wextra
PengMotionWallpaperPrefs_FRAMEWORKS = UIKit Foundation CoreFoundation AVFoundation AVKit PhotosUI UniformTypeIdentifiers
PengMotionWallpaperPrefs_PRIVATE_FRAMEWORKS = Preferences
PengMotionWallpaperPrefs_INSTALL_PATH = /Library/PreferenceBundles
PengMotionWallpaperPrefs_RESOURCE_DIRS = Resources
PengMotionWallpaperPrefs_RESOURCE_FILES = Info.plist
include $(THEOS_MAKE_PATH)/bundle.mk
