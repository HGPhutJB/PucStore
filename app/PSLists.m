#import "PSLists.h"
#import "PSCore.h"

static NSString *const kSources = @"sources";

static NSArray<NSString *> *allSources(void) {
    NSArray *own = [NSUserDefaults.standardUserDefaults stringArrayForKey:kSources] ?: @[];
    return [@[@PUC_SOURCE] arrayByAddingObjectsFromArray:own];
}

// Reads AltStore-style sources: apps[].{version, downloadURL} or apps[].versions[0]
static void loadSources(void (^done)(NSArray<NSDictionary *> *apps, NSArray<NSString *> *errors)) {
    NSMutableArray *result = [NSMutableArray array];
    NSMutableArray *errors = [NSMutableArray array];
    dispatch_group_t group = dispatch_group_create();
    for (NSString *source in allSources()) {
        NSURL *url = [NSURL URLWithString:source];
        if (!url) continue;
        dispatch_group_enter(group);
        NSURLRequest *req = [NSURLRequest requestWithURL:url cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:20];
        [[NSURLSession.sharedSession dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *r, NSError *e) {
            NSDictionary *json = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL] : nil;
            NSArray *apps = [json isKindOfClass:[NSDictionary class]] ? json[@"apps"] : nil;
            if (![apps isKindOfClass:[NSArray class]]) @synchronized (result) {
                [errors addObject:[NSString stringWithFormat:@"%@\n%@", source, e.localizedDescription ?: [NSString stringWithFormat:@"HTTP %ld", (long)((NSHTTPURLResponse *)r).statusCode]]];
            }
            else for (NSDictionary *app in apps) {
                if (![app isKindOfClass:[NSDictionary class]]) continue;
                NSArray *versions = app[@"versions"];
                if (![versions isKindOfClass:[NSArray class]] || !versions.count) versions = @[@{}];
                for (NSDictionary *v in versions) {
                    if (![v isKindOfClass:[NSDictionary class]]) continue;
                    NSMutableDictionary *m = [app mutableCopy];
                    [m addEntriesFromDictionary:v];
                    for (NSString *key in @[@"name", @"bundleIdentifier", @"version", @"downloadURL", @"iconURL"])
                        if (m[key] && ![m[key] isKindOfClass:[NSString class]]) [m removeObjectForKey:key];
                    if (m[@"name"] && m[@"downloadURL"]) @synchronized (result) { [result addObject:m]; }
                }
            }
            dispatch_group_leave(group);
        }] resume];
    }
    dispatch_group_notify(group, dispatch_get_main_queue(), ^{ done(result, errors); });
}

static UITableViewCell *cellFor(UITableView *table) {
    UITableViewCell *cell = [table dequeueReusableCellWithIdentifier:@"c"];
    if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"c"];
    cell.detailTextLabel.textColor = UIColor.grayColor;
    cell.accessoryView = nil;
    return cell;
}

static UIImage *fitIcon(UIImage *image, CGFloat s) {
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(s, s), NO, 0);
    [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, 0, s, s) cornerRadius:s * 0.22] addClip];
    if (image) [image drawInRect:CGRectMake(0, 0, s, s)];
    else { [[UIColor colorWithWhite:0.85 alpha:1] setFill]; UIRectFill(CGRectMake(0, 0, s, s)); }
    UIImage *out = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return out;
}

static void addAction(UIAlertController *a, NSString *title, UIAlertActionStyle style, void (^block)(void)) {
    [a addAction:[UIAlertAction actionWithTitle:title style:style handler:^(UIAlertAction *x) { if (block) block(); }]];
}

@implementation PSBase

- (instancetype)init {
    return [super initWithStyle:UITableViewStyleGrouped];
}

- (void)alert:(NSString *)title message:(NSString *)message {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:title message:message preferredStyle:UIAlertControllerStyleAlert];
    addAction(a, L(@"OK"), UIAlertActionStyleCancel, nil);
    [self presentViewController:a animated:YES completion:nil];
}

// Shows a spinner alert, runs work off the main thread, then reports
- (void)busy:(NSString *)title work:(NSString *(^)(void))work done:(void (^)(NSString *error))done {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:title message:nil preferredStyle:UIAlertControllerStyleAlert];
    [self presentViewController:a animated:YES completion:^{
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            NSString *error = work();
            dispatch_async(dispatch_get_main_queue(), ^{
                [a dismissViewControllerAnimated:YES completion:^{ done(error); }];
            });
        });
    }];
}

- (void)installPath:(NSString *)path {
    [self busy:L(@"Installing…") work:^{ return PSInstall(path); } done:^(NSString *error) {
        [self alert:error ? L(@"Error") : L(@"Installed") message:error];
        [self viewWillAppear:NO];
    }];
}

- (void)downloadAndInstall:(NSURL *)url {
    if (!url) return;
    UIAlertController *a = [UIAlertController alertControllerWithTitle:L(@"Downloading…") message:@"" preferredStyle:UIAlertControllerStyleAlert];
    NSString *dest = [NSTemporaryDirectory() stringByAppendingPathComponent:@"download.ipa"];
    __block NSTimer *timer = nil;
    NSURLSessionDownloadTask *task = [NSURLSession.sharedSession downloadTaskWithURL:url completionHandler:^(NSURL *file, NSURLResponse *response, NSError *error) {
        NSString *failure = error.localizedDescription;
        NSInteger code = [response isKindOfClass:[NSHTTPURLResponse class]] ? ((NSHTTPURLResponse *)response).statusCode : 200;
        if (!failure && code >= 400) failure = [NSString stringWithFormat:@"HTTP %ld", (long)code];
        if (!failure) {
            [NSFileManager.defaultManager removeItemAtPath:dest error:NULL];
            NSError *moveError = nil;
            if (![NSFileManager.defaultManager moveItemAtURL:file toURL:[NSURL fileURLWithPath:dest] error:&moveError])
                failure = moveError.localizedDescription;
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            [timer invalidate];
            if (error.code == NSURLErrorCancelled) return;
            [a dismissViewControllerAnimated:YES completion:^{
                if (failure) [self alert:L(@"Error") message:failure];
                else [self installPath:dest];
            }];
        });
    }];
    addAction(a, L(@"Cancel"), UIAlertActionStyleCancel, ^{ [timer invalidate]; [task cancel]; });
    timer = [NSTimer scheduledTimerWithTimeInterval:0.3 repeats:YES block:^(NSTimer *t) {
        a.message = [NSString stringWithFormat:@"%.1f MB", task.countOfBytesReceived / 1e6];
    }];
    [self presentViewController:a animated:YES completion:^{ [task resume]; }];
}

- (void)askText:(NSString *)title then:(void (^)(NSString *text))then {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:title message:nil preferredStyle:UIAlertControllerStyleAlert];
    [a addTextFieldWithConfigurationHandler:^(UITextField *f) { f.placeholder = @"https://"; f.keyboardType = UIKeyboardTypeURL; }];
    addAction(a, L(@"Cancel"), UIAlertActionStyleCancel, nil);
    __weak UIAlertController *weak = a;
    addAction(a, L(@"OK"), UIAlertActionStyleDefault, ^{ then(weak.textFields.firstObject.text); });
    [self presentViewController:a animated:YES completion:nil];
}

- (void)addSourceThen:(void (^)(void))then {
    [self askText:L(@"Add Source…") then:^(NSString *text) {
        if (![text hasPrefix:@"http"] || [allSources() containsObject:text]) return;
        NSArray *own = [NSUserDefaults.standardUserDefaults stringArrayForKey:kSources] ?: @[];
        [NSUserDefaults.standardUserDefaults setObject:[own arrayByAddingObject:text] forKey:kSources];
        then();
    }];
}

- (void)exportApp:(LSApplicationProxy *)app {
    NSString *name = [NSString stringWithFormat:@"%@_%@.ipa", app.applicationIdentifier, app.shortVersionString ?: @"0"];
    NSString *out = [@"/var/mobile/Documents/pucstore" stringByAppendingPathComponent:name];
    NSString *dir = app.bundleURL.path;
    [self busy:L(@"Exporting…") work:^{ return PSExport(dir, out); } done:^(NSString *error) {
        if (error) { [self alert:L(@"Error") message:error]; return; }
        UIActivityViewController *share = [[UIActivityViewController alloc] initWithActivityItems:@[[NSURL fileURLWithPath:out]] applicationActivities:nil];
        share.popoverPresentationController.sourceView = self.view;
        [self presentViewController:share animated:YES completion:nil];
    }];
}

@end

@interface PSApps () <UIDocumentPickerDelegate>
@end

@implementation PSApps {
    NSArray<LSApplicationProxy *> *_apps;
    NSDictionary<NSString *, NSDictionary *> *_updates;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemAdd target:self action:@selector(add)];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    _apps = PSUserApps();
    [self.tableView reloadData];
    loadSources(^(NSArray<NSDictionary *> *available, NSArray<NSString *> *errors) {
        NSMutableDictionary *updates = [NSMutableDictionary dictionary];
        for (LSApplicationProxy *app in self->_apps) for (NSDictionary *a in available) {
            if (![a[@"bundleIdentifier"] isEqualToString:app.applicationIdentifier]) continue;
            NSString *current = updates[app.applicationIdentifier][@"version"] ?: app.shortVersionString;
            if (current && [a[@"version"] compare:current options:NSNumericSearch] == NSOrderedDescending)
                updates[app.applicationIdentifier] = a;
        }
        self->_updates = updates;
        [self.tableView reloadData];
    });
}

- (void)add {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:nil message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    addAction(a, L(@"Install IPA File"), UIAlertActionStyleDefault, ^{
        UIDocumentPickerViewController *p = [[UIDocumentPickerViewController alloc] initWithDocumentTypes:@[@"com.apple.itunes.ipa"] inMode:UIDocumentPickerModeImport];
        p.delegate = self;
        [self presentViewController:p animated:YES completion:nil];
    });
    addAction(a, L(@"Install from URL"), UIAlertActionStyleDefault, ^{
        [self askText:L(@"Install from URL") then:^(NSString *text) { [self downloadAndInstall:[NSURL URLWithString:text]]; }];
    });
    addAction(a, L(@"Cancel"), UIAlertActionStyleCancel, nil);
    a.popoverPresentationController.barButtonItem = self.navigationItem.rightBarButtonItem;
    [self presentViewController:a animated:YES completion:nil];
}

- (void)documentPicker:(UIDocumentPickerViewController *)p didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    // wait for the picker to finish dismissing before presenting the progress alert
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 2), dispatch_get_main_queue(), ^{
        [self installPath:urls.firstObject.path];
    });
}

- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s {
    return _apps.count;
}

- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)ip {
    UITableViewCell *cell = cellFor(t);
    LSApplicationProxy *app = _apps[ip.row];
    cell.textLabel.text = app.localizedName;
    cell.detailTextLabel.text = [NSString stringWithFormat:@"%@ • %@", app.shortVersionString ?: @"?", app.applicationIdentifier];
    if (_updates[app.applicationIdentifier]) {
        cell.detailTextLabel.text = [NSString stringWithFormat:L(@"Update %@ available"), _updates[app.applicationIdentifier][@"version"]];
        cell.detailTextLabel.textColor = self.view.tintColor;
    }
    cell.imageView.image = fitIcon([UIImage _applicationIconImageForBundleIdentifier:app.applicationIdentifier format:2 scale:UIScreen.mainScreen.scale], 40);
    return cell;
}

- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [t deselectRowAtIndexPath:ip animated:YES];
    LSApplicationProxy *app = _apps[ip.row];
    NSDictionary *update = _updates[app.applicationIdentifier];
    UIAlertController *a = [UIAlertController alertControllerWithTitle:app.localizedName message:app.applicationIdentifier preferredStyle:UIAlertControllerStyleActionSheet];
    if (update) addAction(a, L(@"Update"), UIAlertActionStyleDefault, ^{ [self downloadAndInstall:[NSURL URLWithString:update[@"downloadURL"]]]; });
    addAction(a, L(@"Export IPA"), UIAlertActionStyleDefault, ^{ [self exportApp:app]; });
    addAction(a, L(@"Uninstall"), UIAlertActionStyleDestructive, ^{
        NSString *bid = app.applicationIdentifier;
        [self busy:L(@"Uninstalling…") work:^{ return PSUninstall(bid) ? nil : L(@"Could not uninstall."); } done:^(NSString *error) {
            if (error) [self alert:L(@"Error") message:error];
            [self viewWillAppear:NO];
        }];
    });
    addAction(a, L(@"Cancel"), UIAlertActionStyleCancel, nil);
    a.popoverPresentationController.sourceView = [t cellForRowAtIndexPath:ip];
    [self presentViewController:a animated:YES completion:nil];
}

@end

static NSString *appKey(NSDictionary *app) {
    return app[@"bundleIdentifier"] ?: app[@"downloadURL"];
}

@interface PSStore () <UISearchResultsUpdating>
@end

@implementation PSStore {
    NSArray<NSArray<NSDictionary *> *> *_all, *_apps;   // one group per app, newest version first
    NSString *_note;
    UISearchController *_search;
    NSCache *_icons;
    NSMutableDictionary *_busy;              // downloadURL -> download task, or @"installing"
    NSDictionary<NSString *, NSString *> *_installed;   // bundle id -> version
    NSTimer *_timer;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    _icons = [NSCache new];
    _busy = [NSMutableDictionary dictionary];
    self.tableView.rowHeight = 84;
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemAdd target:self action:@selector(add)];
    self.refreshControl = [UIRefreshControl new];
    [self.refreshControl addTarget:self action:@selector(reload) forControlEvents:UIControlEventValueChanged];
    _search = [[UISearchController alloc] initWithSearchResultsController:nil];
    _search.searchResultsUpdater = self;
    _search.dimsBackgroundDuringPresentation = NO;
    self.navigationItem.searchController = _search;
    self.navigationItem.hidesSearchBarWhenScrolling = NO;
    self.definesPresentationContext = YES;
}

- (void)updateSearchResultsForSearchController:(UISearchController *)search {
    [self filter];
}

- (void)filter {
    NSString *q = _search.searchBar.text;
    NSMutableArray *found = [NSMutableArray array];
    for (NSArray *group in _all) {
        NSDictionary *app = group.firstObject;
        if (!q.length || [app[@"name"] localizedStandardContainsString:q] || [app[@"bundleIdentifier"] localizedStandardContainsString:q])
            [found addObject:group];
    }
    _apps = found;
    [self.tableView reloadData];
}

- (NSString *)tableView:(UITableView *)t titleForFooterInSection:(NSInteger)s {
    return _note;
}

- (void)add {
    __weak PSStore *weak = self;
    [self addSourceThen:^{ [weak reload]; }];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self reload];
}

- (void)reload {
    NSMutableDictionary *installed = [NSMutableDictionary dictionary];
    for (LSApplicationProxy *p in PSUserApps()) installed[p.applicationIdentifier] = p.shortVersionString ?: @"0";
    _installed = installed;
    [self.tableView reloadData];
    loadSources(^(NSArray<NSDictionary *> *apps, NSArray<NSString *> *errors) {
        NSMutableArray *groups = [NSMutableArray array];
        NSMutableDictionary<NSString *, NSMutableArray *> *byKey = [NSMutableDictionary dictionary];
        for (NSDictionary *app in apps) {
            NSMutableArray *group = byKey[appKey(app)];
            if (!group) { group = byKey[appKey(app)] = [NSMutableArray array]; [groups addObject:group]; }
            [group addObject:app];
        }
        for (NSMutableArray *group in groups)
            [group sortWithOptions:NSSortStable usingComparator:^(NSDictionary *a, NSDictionary *b) {
                return [b[@"version"] ?: @"" compare:a[@"version"] ?: @"" options:NSNumericSearch];
            }];
        self->_all = groups;
        self->_note = errors.count ? [errors componentsJoinedByString:@"\n\n"] : (apps.count ? nil : L(@"No apps in your sources yet."));
        [self.refreshControl endRefreshing];
        [self filter];
    });
}

- (void)style:(UIButton *)button for:(NSArray *)group {
    NSDictionary *app = group.firstObject;
    id state = _busy[appKey(app)];
    NSString *have = app[@"bundleIdentifier"] ? _installed[app[@"bundleIdentifier"]] : nil;
    NSString *title = L(@"GET");
    BOOL enabled = YES;
    if ([state isKindOfClass:[NSURLSessionTask class]]) {
        NSURLSessionTask *task = state;
        long long total = task.countOfBytesExpectedToReceive;
        title = total > 0 ? [NSString stringWithFormat:@"%lld%%", task.countOfBytesReceived * 100 / total] : @"…";
    } else if (state) {
        title = L(@"Installing…");
        enabled = NO;
    } else if (have && [app[@"version"] compare:have options:NSNumericSearch] == NSOrderedDescending) {
        title = L(@"UPDATE");
    } else if (have && group.count > 1) {
        title = L(@"GET");   // other versions can still be picked
    } else if (have) {
        title = L(@"INSTALLED");
        enabled = NO;
    }
    button.enabled = enabled;
    [button setTitle:title forState:UIControlStateNormal];
}

- (void)tick {
    for (NSIndexPath *ip in self.tableView.indexPathsForVisibleRows) {
        UIButton *button = (UIButton *)[self.tableView cellForRowAtIndexPath:ip].accessoryView;
        if (ip.row < (NSInteger)_apps.count) [self style:button for:_apps[ip.row]];
    }
    if (!_busy.count) { [_timer invalidate]; _timer = nil; }
}

// Downloads and installs in the row; tapping again while downloading cancels
- (void)get:(NSDictionary *)app {
    NSString *key = appKey(app);
    id state = _busy[key];
    if ([state isKindOfClass:[NSURLSessionTask class]]) { [state cancel]; return; }
    NSURL *url = [NSURL URLWithString:app[@"downloadURL"]];
    if (state || !url) return;
    NSString *dest = [NSTemporaryDirectory() stringByAppendingPathComponent:[NSUUID.UUID.UUIDString stringByAppendingString:@".ipa"]];
    void (^finish)(NSString *) = ^(NSString *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [NSFileManager.defaultManager removeItemAtPath:dest error:NULL];
            [self->_busy removeObjectForKey:key];
            if (error) [self alert:L(@"Error") message:error];
            [self reload];
        });
    };
    NSURLSessionDownloadTask *task = [NSURLSession.sharedSession downloadTaskWithURL:url completionHandler:^(NSURL *file, NSURLResponse *response, NSError *error) {
        if (error) { finish(error.code == NSURLErrorCancelled ? nil : error.localizedDescription); return; }
        NSInteger code = [response isKindOfClass:[NSHTTPURLResponse class]] ? ((NSHTTPURLResponse *)response).statusCode : 200;
        if (code >= 400) { finish([NSString stringWithFormat:@"HTTP %ld", (long)code]); return; }
        NSError *moveError = nil;
        if (![NSFileManager.defaultManager moveItemAtURL:file toURL:[NSURL fileURLWithPath:dest] error:&moveError]) {
            finish(moveError.localizedDescription);
            return;
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            self->_busy[key] = @"installing";
            [self tick];
            dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{ finish(PSInstall(dest)); });
        });
    }];
    _busy[key] = task;
    [task resume];
    if (!_timer) _timer = [NSTimer scheduledTimerWithTimeInterval:0.3 target:self selector:@selector(tick) userInfo:nil repeats:YES];
    [self tick];
}

- (void)tapped:(UIButton *)button {
    NSArray<NSDictionary *> *group = _apps[button.tag];
    if (group.count == 1 || _busy[appKey(group.firstObject)]) { [self get:group.firstObject]; return; }
    UIAlertController *a = [UIAlertController alertControllerWithTitle:group.firstObject[@"name"] message:L(@"Choose a version") preferredStyle:UIAlertControllerStyleActionSheet];
    for (NSDictionary *app in group) {
        NSString *file = [NSURL URLWithString:app[@"downloadURL"]].lastPathComponent;
        addAction(a, [NSString stringWithFormat:@"%@ (%@)", app[@"version"] ?: @"?", file ?: @""], UIAlertActionStyleDefault, ^{ [self get:app]; });
    }
    addAction(a, L(@"Cancel"), UIAlertActionStyleCancel, nil);
    a.popoverPresentationController.sourceView = button;
    [(self.presentedViewController ?: self) presentViewController:a animated:YES completion:nil];
}

- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s {
    return _apps.count;
}

- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)ip {
    UITableViewCell *cell = cellFor(t);
    NSDictionary *app = _apps[ip.row].firstObject;
    id text = app[@"localizedDescription"];
    cell.textLabel.text = app[@"name"];
    cell.detailTextLabel.numberOfLines = 2;
    cell.detailTextLabel.text = [text isKindOfClass:[NSString class]] && [text length] ? text : app[@"version"];
    NSString *icon = app[@"iconURL"];
    UIImage *image = icon ? [_icons objectForKey:icon] : nil;
    cell.imageView.image = fitIcon(image, 60);
    NSURL *url = icon ? [NSURL URLWithString:icon] : nil;
    if (!image && url) {
        [[NSURLSession.sharedSession dataTaskWithURL:url completionHandler:^(NSData *d, NSURLResponse *r, NSError *e) {
            UIImage *loaded = d ? [UIImage imageWithData:d] : nil;
            if (!loaded) return;
            dispatch_async(dispatch_get_main_queue(), ^{
                [self->_icons setObject:loaded forKey:icon];
                [t reloadData];
            });
        }] resume];
    }
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    button.frame = CGRectMake(0, 0, 82, 30);
    button.backgroundColor = [UIColor colorWithRed:0.94 green:0.94 blue:0.97 alpha:1];
    button.layer.cornerRadius = 15;
    button.titleLabel.font = [UIFont boldSystemFontOfSize:13];
    button.titleLabel.adjustsFontSizeToFitWidth = YES;
    button.tag = ip.row;
    [button addTarget:self action:@selector(tapped:) forControlEvents:UIControlEventTouchUpInside];
    [self style:button for:_apps[ip.row]];
    cell.accessoryView = button;
    return cell;
}

- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [t deselectRowAtIndexPath:ip animated:YES];
    NSDictionary *app = _apps[ip.row].firstObject;
    id text = app[@"localizedDescription"];
    [self alert:app[@"name"] message:[NSString stringWithFormat:@"%@\n%@", app[@"version"] ?: @"", [text isKindOfClass:[NSString class]] ? text : @""]];
}

@end

@implementation PSExportList {
    NSArray<LSApplicationProxy *> *_apps;
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    _apps = PSAllUserApps();
    [self.tableView reloadData];
}

- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s {
    return _apps.count;
}

- (NSString *)tableView:(UITableView *)t titleForFooterInSection:(NSInteger)s {
    return L(@"App Store apps stay encrypted, so their IPA may not install again.");
}

- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)ip {
    UITableViewCell *cell = cellFor(t);
    LSApplicationProxy *app = _apps[ip.row];
    cell.textLabel.text = app.localizedName;
    cell.detailTextLabel.text = [NSString stringWithFormat:@"%@ • %@", app.shortVersionString ?: @"?", app.applicationIdentifier];
    cell.imageView.image = fitIcon([UIImage _applicationIconImageForBundleIdentifier:app.applicationIdentifier format:2 scale:UIScreen.mainScreen.scale], 40);
    return cell;
}

- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [t deselectRowAtIndexPath:ip animated:YES];
    [self exportApp:_apps[ip.row]];
}

@end

@implementation PSSettings

- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s {
    return allSources().count + 1;
}

- (NSString *)tableView:(UITableView *)t titleForHeaderInSection:(NSInteger)s {
    return L(@"Sources");
}

- (NSString *)tableView:(UITableView *)t titleForFooterInSection:(NSInteger)s {
    return @"pucstore 1.4.0 • GPL-3.0\nAppSync Unified © Karen/あけみ, Linus Yang\nAFC2 © saurik, Cannathea";
}

- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)ip {
    UITableViewCell *cell = cellFor(t);
    BOOL isAdd = ip.row == (NSInteger)allSources().count;
    cell.textLabel.text = isAdd ? L(@"Add Source…") : allSources()[ip.row];
    cell.textLabel.textColor = isAdd ? self.view.tintColor : UIColor.blackColor;
    cell.textLabel.lineBreakMode = NSLineBreakByTruncatingMiddle;
    cell.detailTextLabel.text = nil;
    cell.imageView.image = nil;
    return cell;
}

- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [t deselectRowAtIndexPath:ip animated:YES];
    if (ip.row != (NSInteger)allSources().count) return;
    [self addSourceThen:^{ [t reloadData]; }];
}

// swipe to delete; row 0 is the built-in source
- (BOOL)tableView:(UITableView *)t canEditRowAtIndexPath:(NSIndexPath *)ip {
    return ip.row > 0 && ip.row < (NSInteger)allSources().count;
}

- (void)tableView:(UITableView *)t commitEditingStyle:(UITableViewCellEditingStyle)style forRowAtIndexPath:(NSIndexPath *)ip {
    NSMutableArray *own = [[NSUserDefaults.standardUserDefaults stringArrayForKey:kSources] mutableCopy];
    [own removeObjectAtIndex:ip.row - 1];
    [NSUserDefaults.standardUserDefaults setObject:own forKey:kSources];
    [t deleteRowsAtIndexPaths:@[ip] withRowAnimation:UITableViewRowAnimationAutomatic];
}

@end
