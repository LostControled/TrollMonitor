ARCHS = arm64 arm64e
TARGET := iphone:clang:16.5:14.0
INSTALL_TARGET_PROCESSES = SpringBoard

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = TrollMonitor
TrollMonitor_FILES = Tweak.xm
TrollMonitor_CFLAGS = -fobjc-arc
TrollMonitor_FRAMEWORKS = UIKit
TrollMonitor_PRIVATE_FRAMEWORKS =

include $(THEOS_MAKE_PATH)/tweak.mk

after-install::
	install.exec "killall -9 SpringBoard"
