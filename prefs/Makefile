TARGET := iphone:clang:latest:16.0
ARCHS = arm64 arm64e
THEOS_PACKAGE_SCHEME = rootless

include $(THEOS)/makefiles/common.mk

BUNDLE_NAME = ChatHTPNPrefs
ChatHTPNPrefs_FILES = CHRootListController.m CHChatListController.m
CH_VERSION := $(shell sed -n 's/^Version: //p' ../control)
ChatHTPNPrefs_CFLAGS = -fobjc-arc -DCH_VERSION='@"$(CH_VERSION)"'
ChatHTPNPrefs_FRAMEWORKS = UIKit Foundation
ChatHTPNPrefs_LDFLAGS = -F$(CURDIR)/Frameworks -framework Preferences
ChatHTPNPrefs_INSTALL_PATH = /Library/PreferenceBundles

include $(THEOS_MAKE_PATH)/bundle.mk
