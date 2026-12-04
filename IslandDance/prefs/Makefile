ARCHS = arm64 arm64e
TARGET = iphone:clang:latest:15.0
THEOS_PACKAGE_SCHEME = rootless
include $(THEOS)/makefiles/common.mk
BUNDLE_NAME = PengIslandDancePrefs
PengIslandDancePrefs_FILES = IslandDancePrefs.m
PengIslandDancePrefs_FRAMEWORKS = UIKit Foundation PhotosUI Photos UniformTypeIdentifiers ImageIO QuartzCore
PengIslandDancePrefs_PRIVATE_FRAMEWORKS = Preferences
PengIslandDancePrefs_CFLAGS = -fobjc-arc -Wall
PengIslandDancePrefs_INSTALL_PATH = /Library/PreferenceBundles
PengIslandDancePrefs_RESOURCE_DIRS = Resources
PengIslandDancePrefs_RESOURCE_FILES = Info.plist
include $(THEOS_MAKE_PATH)/bundle.mk
