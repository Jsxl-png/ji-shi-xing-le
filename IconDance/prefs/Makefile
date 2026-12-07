ARCHS = arm64 arm64e
TARGET = iphone:clang:16.5:15.0
THEOS_PACKAGE_SCHEME ?= rootless
include $(THEOS)/makefiles/common.mk
BUNDLE_NAME = IDPrefs
IDPrefs_FILES = IDPrefsController.m
IDPrefs_CFLAGS = -fobjc-arc -Wall -Wextra
IDPrefs_FRAMEWORKS = UIKit Foundation CoreFoundation
IDPrefs_PRIVATE_FRAMEWORKS = Preferences
IDPrefs_INSTALL_PATH = /Library/PreferenceBundles
IDPrefs_RESOURCE_FILES = Info.plist Root.plist icon.png icon@2x.png icon@3x.png
ifeq ($(THEOS_PACKAGE_SCHEME),roothide)
IDPrefs_LIBRARIES = roothide
endif
include $(THEOS_MAKE_PATH)/bundle.mk
