TARGET := iphone:clang:16.5:15.0
THEOS_PACKAGE_SCHEME ?= rootless
ifeq ($(THEOS_PACKAGE_SCHEME),roothide)
ARCHS := arm64e
else
ARCHS := arm64 arm64e
endif
include $(THEOS)/makefiles/common.mk

BUNDLE_NAME = VSBLockScreenPrefs
VSBLockScreenPrefs_FILES = VSBRootListController.m VSBLibraryViewController.m VSBPrefsSupport.m
VSBLockScreenPrefs_CFLAGS = -fobjc-arc
VSBLockScreenPrefs_FRAMEWORKS = UIKit AVFoundation CoreMedia Photos PhotosUI UniformTypeIdentifiers QuartzCore
VSBLockScreenPrefs_PRIVATE_FRAMEWORKS = Preferences
VSBLockScreenPrefs_INSTALL_PATH = /Library/PreferenceBundles
VSBLockScreenPrefs_RESOURCE_DIRS = Resources
# Copy the prefs-agent-owned canonical file during the normal bundle resource phase.
VSBLockScreenPrefs_RESOURCE_FILES = Root.plist
ifeq ($(THEOS_PACKAGE_SCHEME),roothide)
VSBLockScreenPrefs_LDFLAGS += -lroothide
endif

include $(THEOS_MAKE_PATH)/bundle.mk
