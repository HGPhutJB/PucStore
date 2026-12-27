#import <UIKit/UIKit.h>

#define L(k) NSLocalizedString(k, nil)

@interface LSApplicationProxy : NSObject
@property (readonly) NSString *applicationIdentifier, *localizedName, *shortVersionString, *applicationType;
@property (readonly) NSURL *bundleURL;
@end

@interface UIImage (PSPrivate)
+ (UIImage *)_applicationIconImageForBundleIdentifier:(NSString *)bid format:(int)format scale:(CGFloat)scale;
@end

NSArray<LSApplicationProxy *> *PSAllUserApps(void);
NSArray<LSApplicationProxy *> *PSUserApps(void);          // only those installed by pucstore
NSDictionary *PSInfoFromIPA(NSString *ipa);
NSString *PSInstall(NSString *ipa);                       // nil = OK, else error text
BOOL PSUninstall(NSString *bid);
NSString *PSExport(NSString *appDir, NSString *outPath);  // nil = OK, else error text
