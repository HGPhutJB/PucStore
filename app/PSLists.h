#import <UIKit/UIKit.h>

@interface PSBase : UITableViewController
- (void)installPath:(NSString *)path;
- (void)downloadAndInstall:(NSURL *)url;
- (void)alert:(NSString *)title message:(NSString *)message;
@end
@interface PSApps : PSBase
@end
@interface PSStore : PSBase
@end
@interface PSExportList : PSBase
@end
@interface PSSettings : PSBase
@end
