TARGET := iphone:clang:latest:16.0
ARCHS = arm64 arm64e
THEOS_PACKAGE_SCHEME = rootless
INSTALL_TARGET_PROCESSES = SpringBoard

include $(THEOS)/makefiles/common.mk

WD_VERSION := $(shell sed -n 's/^Version: //p' control)
TWEAK_NAME = ChatHTPNCuaSo ChatHTPNCuaSoApp
ChatHTPNCuaSoApp_FILES = AppFix.m
ChatHTPNCuaSoApp_CFLAGS = -fobjc-arc
ChatHTPNCuaSoApp_FRAMEWORKS = UIKit Foundation
ChatHTPNCuaSo_FILES = Tweak.m WDUtil.m WDHost.m WDWindow.m WDDock.m WDStatusBar.m
ChatHTPNCuaSo_CFLAGS = -fobjc-arc -DWD_VERSION='@"$(WD_VERSION)"'
ChatHTPNCuaSo_FRAMEWORKS = UIKit Foundation CoreGraphics QuartzCore

include $(THEOS_MAKE_PATH)/tweak.mk
