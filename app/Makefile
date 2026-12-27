include $(THEOS)/makefiles/common.mk

PUC_REPO ?= $(if $(GITHUB_REPOSITORY),$(GITHUB_REPOSITORY),OWNER/pucstore)

APPLICATION_NAME = pucstore
pucstore_FILES = main.m PSCore.m PSLists.m ../vendor/minizip/zip.c ../vendor/minizip/unzip.c ../vendor/minizip/ioapi.c
pucstore_FRAMEWORKS = UIKit CoreGraphics
pucstore_PRIVATE_FRAMEWORKS = MobileCoreServices
pucstore_LIBRARIES = z
pucstore_CFLAGS = -fobjc-arc -I../vendor/minizip -DPUC_SOURCE=\"https://raw.githubusercontent.com/$(PUC_REPO)/main/repo.json\" -Wno-deprecated-declarations -Wno-strict-prototypes -Wno-incompatible-pointer-types-discards-qualifiers
pucstore_CODESIGN_FLAGS = -Sentitlements.plist

include $(THEOS_MAKE_PATH)/application.mk
