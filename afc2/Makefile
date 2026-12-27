include $(THEOS)/makefiles/common.mk

TOOL_NAME = extrainst_
extrainst__FILES = extrainst.mm
extrainst__FRAMEWORKS = Foundation
extrainst__INSTALL_PATH = /DEBIAN
extrainst__LIBRARIES = z
extrainst__CODESIGN_FLAGS = -Sentitlements.xml
extrainst__CFLAGS = -fobjc-arc -Wno-deprecated-declarations

TWEAK_NAME = afc2dService
afc2dService_FILES = afc2dService.xm
afc2dService_LIBRARIES = substrate
afc2dService_CFLAGS = -fobjc-arc

include $(THEOS_MAKE_PATH)/tool.mk
include $(THEOS_MAKE_PATH)/tweak.mk
