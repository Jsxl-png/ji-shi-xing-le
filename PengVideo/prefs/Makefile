TARGET := iphone:clang:16.5:15.0
ARCHS := arm64 arm64e
THEOS_PACKAGE_SCHEME := rootless

include $(THEOS)/makefiles/common.mk

BUNDLE_NAME := PengVideoPrefs
PengVideoPrefs_FILES := PVRootListController.m
PengVideoPrefs_CFLAGS := -fobjc-arc -Wall -Wextra
PengVideoPrefs_FRAMEWORKS := Foundation UIKit AVFoundation AVKit PhotosUI UniformTypeIdentifiers ImageIO
PengVideoPrefs_PRIVATE_FRAMEWORKS := Preferences
PengVideoPrefs_INSTALL_PATH := /Library/PreferenceBundles
PengVideoPrefs_RESOURCE_DIRS := Resources
PengVideoPrefs_RESOURCE_FILES := Info.plist

include $(THEOS_MAKE_PATH)/bundle.mk
