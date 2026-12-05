ARCHS = arm64 arm64e
TARGET = iphone:clang:16.5:15.0
# Inherit the parent's scheme, also defaulting safely when built directly.
THEOS_PACKAGE_SCHEME ?= rootless
ifneq ($(words $(THEOS_PACKAGE_SCHEME)),1)
$(error THEOS_PACKAGE_SCHEME must be exactly rootless or roothide)
endif
ifeq ($(filter rootless roothide,$(THEOS_PACKAGE_SCHEME)),)
$(error THEOS_PACKAGE_SCHEME must be exactly rootless or roothide)
endif
export THEOS_PACKAGE_SCHEME
include $(THEOS)/makefiles/common.mk
BUNDLE_NAME = PengSwitchPrefs
PengSwitchPrefs_FILES = PSPrefs.m
PengSwitchPrefs_CFLAGS = -fobjc-arc -Wno-deprecated-declarations
PengSwitchPrefs_FRAMEWORKS = UIKit Foundation Photos PhotosUI UniformTypeIdentifiers ImageIO QuartzCore
PengSwitchPrefs_PRIVATE_FRAMEWORKS = Preferences
PengSwitchPrefs_LIBRARIES = sandy
PengSwitchPrefs_INSTALL_PATH = /Library/PreferenceBundles
PengSwitchPrefs_RESOURCE_FILES = Info.plist generated/icon.png generated/icon@2x.png generated/icon@3x.png
include $(THEOS_MAKE_PATH)/bundle.mk
