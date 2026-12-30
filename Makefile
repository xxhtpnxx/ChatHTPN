TARGET := iphone:clang:latest:16.0
ARCHS = arm64 arm64e
THEOS_PACKAGE_SCHEME = rootless
INSTALL_TARGET_PROCESSES = SpringBoard

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = ChatHTPN ChatHTPNFaces
ChatHTPN_FILES = Tweak.m CHUtil.m CHStore.m CHBubbles.m
ChatHTPN_CFLAGS = -fobjc-arc
ChatHTPN_FRAMEWORKS = UIKit Foundation CoreGraphics QuartzCore

# Chạy trong Zalo và Messenger để lấy ảnh đại diện
ChatHTPNFaces_FILES = Faces/CHFaces.m Faces/CHZalo.m Faces/CHMess.m Faces/CHHistory.m
ChatHTPNFaces_CFLAGS = -fobjc-arc -Wno-unused-function
ChatHTPNFaces_FRAMEWORKS = UIKit Foundation CoreGraphics QuartzCore

include $(THEOS_MAKE_PATH)/tweak.mk

SUBPROJECTS += prefs
include $(THEOS_MAKE_PATH)/aggregate.mk
