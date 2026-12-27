export TARGET = iphone:clang:14.5:12.0
export ARCHS = arm64
export DEBUG = 0
export FINALPACKAGE = 1

include $(THEOS)/makefiles/common.mk

SUBPROJECTS = app appsync/AppSyncUnified-installd appsync/AppSyncUnified-FrontBoard appsync/pkg-actions afc2

include $(THEOS_MAKE_PATH)/aggregate.mk

after-install::
	install.exec "killall -9 lockdownd SpringBoard; exit 0"

after-stage::
	$(ECHO_NOTHING)mkdir -p $(THEOS_STAGING_DIR)/DEBIAN && cp layout/DEBIAN/postrm $(THEOS_STAGING_DIR)/DEBIAN/ && chmod 755 $(THEOS_STAGING_DIR)/DEBIAN/postrm$(ECHO_END)
