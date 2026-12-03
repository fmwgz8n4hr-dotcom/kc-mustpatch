TARGET := iphone:clang:latest:15.0
ARCHS = arm64 arm64e
INSTALL_TARGET_PROCESSES = DCDriver

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = KCMustPatch
KCMustPatch_FILES = Tweak.xm
KCMustPatch_CFLAGS = -fobjc-arc -fblocks

include $(THEOS)/makefiles/tweak.mk
