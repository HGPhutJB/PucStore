#import "PSLists.h"
#import "PSCore.h"

@interface PSDelegate : UIResponder <UIApplicationDelegate>
@property (nonatomic) UIWindow *window;
@end

@implementation PSDelegate {
    PSApps *_apps;
}

- (BOOL)application:(UIApplication *)app didFinishLaunchingWithOptions:(NSDictionary *)options {
    _apps = [PSApps new];
    NSArray *pages = @[_apps, [PSStore new], [PSExportList new], [PSSettings new]];
    NSArray *titles = @[L(@"Apps"), L(@"Store"), L(@"Export IPA"), L(@"Settings")];
    NSMutableArray *tabs = [NSMutableArray array];
    for (NSUInteger i = 0; i < pages.count; i++) {
        UIViewController *page = pages[i];
        page.title = titles[i];
        UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:page];
        nav.navigationBar.prefersLargeTitles = YES;
        UIGraphicsBeginImageContextWithOptions(CGSizeMake(25, 25), NO, 0);
        UIBezierPath *path = [UIBezierPath bezierPath];
        if (i == 0) for (int n = 0; n < 4; n++)
            [path appendPath:[UIBezierPath bezierPathWithRoundedRect:CGRectMake(2 + (n % 2) * 12, 2 + (n / 2) * 12, 9, 9) cornerRadius:2]];
        if (i == 1) {
            [path appendPath:[UIBezierPath bezierPathWithRect:CGRectMake(11, 2, 3, 13)]];
            [path moveToPoint:CGPointMake(5, 11)]; [path addLineToPoint:CGPointMake(20, 11)]; [path addLineToPoint:CGPointMake(12.5, 18)]; [path closePath];
            [path appendPath:[UIBezierPath bezierPathWithRect:CGRectMake(3, 20, 19, 3)]];
        }
        if (i == 2) {   // arrow leaving a tray
            [path appendPath:[UIBezierPath bezierPathWithRect:CGRectMake(11, 7, 3, 11)]];
            [path moveToPoint:CGPointMake(5, 9)]; [path addLineToPoint:CGPointMake(12.5, 2)]; [path addLineToPoint:CGPointMake(20, 9)]; [path closePath];
            [path appendPath:[UIBezierPath bezierPathWithRect:CGRectMake(3, 20, 19, 3)]];
        }
        if (i == 3) for (int n = 0; n < 3; n++) {
            [path appendPath:[UIBezierPath bezierPathWithRect:CGRectMake(2, 5 + n * 7, 21, 2)]];
            [path appendPath:[UIBezierPath bezierPathWithOvalInRect:CGRectMake(4 + (n == 1 ? 11 : 3), 3 + n * 7, 6, 6)]];
        }
        [path fill];
        nav.tabBarItem.image = UIGraphicsGetImageFromCurrentImageContext();
        UIGraphicsEndImageContext();
        [tabs addObject:nav];
    }
    UITabBarController *root = [UITabBarController new];
    root.viewControllers = tabs;
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    self.window.rootViewController = root;
    [self.window makeKeyAndVisible];
    return YES;
}

// "Open in pucstore" from Safari, Filza, Files
- (BOOL)application:(UIApplication *)app openURL:(NSURL *)url options:(NSDictionary *)options {
    if (!url.fileURL) return NO;
    UITabBarController *root = (UITabBarController *)self.window.rootViewController;
    UIAlertController *a = [UIAlertController alertControllerWithTitle:L(@"Install") message:url.lastPathComponent preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:L(@"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    [a addAction:[UIAlertAction actionWithTitle:L(@"Install") style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
        root.selectedIndex = 0;
        [self->_apps installPath:url.path];
    }]];
    UIViewController *top = root;
    while (top.presentedViewController) top = top.presentedViewController;
    dispatch_async(dispatch_get_main_queue(), ^{ [top presentViewController:a animated:YES completion:nil]; });
    return YES;
}

@end

int main(int argc, char *argv[]) {
    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, NSStringFromClass([PSDelegate class]));
    }
}
