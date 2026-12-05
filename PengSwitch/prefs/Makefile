ARCHS = arm64 arm64e
TARGET = iphone:clang:16.5:15.0
THEOS_PACKAGE_SCHEME = rootless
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
