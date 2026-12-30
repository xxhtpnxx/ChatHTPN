TARGET := iphone:clang:latest:16.0
ARCHS = arm64 arm64e
THEOS_PACKAGE_SCHEME = rootless
INSTALL_TARGET_PROCESSES = SpringBoard

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = ChatHTPN ChatHTPNFaces ChatHTPNInput
ChatHTPN_FILES = Tweak.m CHUtil.m CHStore.m CHBubbles.m
CH_VERSION := $(shell sed -n 's/^Version: //p' control)
ChatHTPN_CFLAGS = -fobjc-arc -DCH_VERSION='@"$(CH_VERSION)"'
ChatHTPN_FRAMEWORKS = UserNotifications UIKit Foundation CoreGraphics QuartzCore

# Chạy trong app đang mở để dùng được bàn phím
ChatHTPNInput_FILES = Input/CHInput.m
ChatHTPNInput_CFLAGS = -fobjc-arc
ChatHTPNInput_FRAMEWORKS = UIKit Foundation QuartzCore

# Chạy trong Zalo và Messenger để lấy ảnh đại diện
ChatHTPNFaces_FILES = Faces/CHFaces.m Faces/CHZalo.m Faces/CHMess.m Faces/CHHistory.m Faces/CHReply.m
ChatHTPNFaces_CFLAGS = -fobjc-arc -Wno-unused-function
ChatHTPNFaces_FRAMEWORKS = UserNotifications UIKit Foundation CoreGraphics QuartzCore

include $(THEOS_MAKE_PATH)/tweak.mk

SUBPROJECTS += prefs
include $(THEOS_MAKE_PATH)/aggregate.mk
