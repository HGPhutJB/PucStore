#import "PSCore.h"
#import <objc/runtime.h>
#include <sys/stat.h>
#include "zip.h"
#include "unzip.h"

@interface LSApplicationWorkspace : NSObject
+ (instancetype)defaultWorkspace;
- (NSArray *)allInstalledApplications;
- (BOOL)installApplication:(NSURL *)url withOptions:(NSDictionary *)options error:(NSError **)error;
- (BOOL)uninstallApplication:(NSString *)bid withOptions:(NSDictionary *)options;
@end

static LSApplicationWorkspace *workspace(void) {
    return [objc_getClass("LSApplicationWorkspace") defaultWorkspace];
}

NSArray<LSApplicationProxy *> *PSAllUserApps(void) {
    NSMutableArray *apps = [NSMutableArray array];
    for (LSApplicationProxy *p in [workspace() allInstalledApplications])
        if ([p.applicationType isEqualToString:@"User"]) [apps addObject:p];
    [apps sortUsingComparator:^(LSApplicationProxy *a, LSApplicationProxy *b) {
        return [a.localizedName ?: @"" localizedCaseInsensitiveCompare:b.localizedName ?: @""];
    }];
    return apps;
}

NSArray<LSApplicationProxy *> *PSUserApps(void) {
    NSMutableArray *apps = [NSMutableArray array];
    NSArray *mine = [NSUserDefaults.standardUserDefaults stringArrayForKey:@"installed"];
    for (LSApplicationProxy *p in PSAllUserApps())
        if ([mine containsObject:p.applicationIdentifier]) [apps addObject:p];
    if (apps.count < mine.count)
        [NSUserDefaults.standardUserDefaults setObject:[apps valueForKey:@"applicationIdentifier"] forKey:@"installed"];
    return apps;
}

NSDictionary *PSInfoFromIPA(NSString *ipa) {
    unzFile zf = unzOpen64(ipa.fileSystemRepresentation);
    if (!zf) return nil;
    NSDictionary *info = nil;
    for (int r = unzGoToFirstFile(zf); r == UNZ_OK && !info; r = unzGoToNextFile(zf)) {
        char name[1024] = {0};
        unz_file_info64 fi;
        if (unzGetCurrentFileInfo64(zf, &fi, name, sizeof(name) - 1, NULL, 0, NULL, 0) != UNZ_OK) break;
        NSArray *parts = [@(name) ?: @"" pathComponents];
        if (parts.count != 3 || ![parts[0] isEqualToString:@"Payload"] || ![parts[2] isEqualToString:@"Info.plist"]) continue;
        if (fi.uncompressed_size > 4 * 1024 * 1024 || unzOpenCurrentFile(zf) != UNZ_OK) break;
        NSMutableData *data = [NSMutableData dataWithLength:(NSUInteger)fi.uncompressed_size];
        int n = unzReadCurrentFile(zf, data.mutableBytes, (unsigned)data.length);
        unzCloseCurrentFile(zf);
        if (n != (int)data.length) break;
        id plist = [NSPropertyListSerialization propertyListWithData:data options:0 format:NULL error:NULL];
        if ([plist isKindOfClass:[NSDictionary class]]) info = plist;
    }
    unzClose(zf);
    return info;
}

NSString *PSInstall(NSString *ipa) {
    NSDictionary *info = PSInfoFromIPA(ipa);
    NSString *bid = info[@"CFBundleIdentifier"];
    if (!bid) return L(@"This file is not a valid IPA.");
    NSString *minOS = info[@"MinimumOSVersion"];
    if (minOS && [minOS compare:UIDevice.currentDevice.systemVersion options:NSNumericSearch] == NSOrderedDescending)
        return [NSString stringWithFormat:L(@"This app requires iOS %@."), minOS];

    // installd deletes the file it is given, so hand it a copy
    NSString *tmp = [NSTemporaryDirectory() stringByAppendingPathComponent:[NSUUID.UUID.UUIDString stringByAppendingString:@".ipa"]];
    NSError *error = nil;
    if (![NSFileManager.defaultManager copyItemAtPath:ipa toPath:tmp error:&error]) return error.localizedDescription;
    BOOL ok = [workspace() installApplication:[NSURL fileURLWithPath:tmp] withOptions:@{@"CFBundleIdentifier": bid} error:&error];
    [NSFileManager.defaultManager removeItemAtPath:tmp error:NULL];
    if (ok) {   // remember what pucstore installed
        NSArray *ids = [NSUserDefaults.standardUserDefaults stringArrayForKey:@"installed"] ?: @[];
        if (![ids containsObject:bid]) [NSUserDefaults.standardUserDefaults setObject:[ids arrayByAddingObject:bid] forKey:@"installed"];
    }
    return ok ? nil : (error.localizedDescription ?: L(@"Installation failed."));
}

BOOL PSUninstall(NSString *bid) {
    return [workspace() uninstallApplication:bid withOptions:nil];
}

static BOOL addEntry(zipFile zf, NSString *path, NSString *name) {
    struct stat st;
    if (lstat(path.fileSystemRepresentation, &st) != 0) return NO;
    if (!S_ISREG(st.st_mode) && !S_ISLNK(st.st_mode)) return YES;   // folders are implied by file paths
    zip_fileinfo fi = {0};
    fi.external_fa = (uLong)st.st_mode << 16;                        // keeps the executable bit and symlinks
    if (zipOpenNewFileInZip4_64(zf, name.UTF8String, &fi, NULL, 0, NULL, 0, NULL, Z_DEFLATED, Z_BEST_SPEED,
                                0, -MAX_WBITS, DEF_MEM_LEVEL, Z_DEFAULT_STRATEGY, NULL, 0,
                                (3 << 8) | 20, 1 << 11, st.st_size >= 0xffffffffLL) != ZIP_OK) return NO;
    BOOL ok = YES;
    if (S_ISLNK(st.st_mode)) {
        char target[1024];
        ssize_t n = readlink(path.fileSystemRepresentation, target, sizeof(target));
        ok = n > 0 && zipWriteInFileInZip(zf, target, (unsigned)n) == ZIP_OK;
    } else {
        FILE *f = fopen(path.fileSystemRepresentation, "rb");
        if (!f) ok = NO;
        static char buf[1 << 16];
        size_t n;
        while (ok && (n = fread(buf, 1, sizeof(buf), f)) > 0) ok = zipWriteInFileInZip(zf, buf, (unsigned)n) == ZIP_OK;
        if (f) { ok = ok && !ferror(f); fclose(f); }
    }
    return zipCloseFileInZip(zf) == ZIP_OK && ok;
}

NSString *PSExport(NSString *appDir, NSString *outPath) {
    NSFileManager *fm = NSFileManager.defaultManager;
    [fm createDirectoryAtPath:outPath.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:NULL];
    zipFile zf = zipOpen64(outPath.fileSystemRepresentation, APPEND_STATUS_CREATE);
    if (!zf) return L(@"Could not create the IPA file.");
    NSString *prefix = [@"Payload" stringByAppendingPathComponent:appDir.lastPathComponent];
    NSDirectoryEnumerator *files = [fm enumeratorAtPath:appDir];
    BOOL ok = files != nil;
    for (NSString *rel in files) {
        if (!ok) break;
        @autoreleasepool {
            ok = addEntry(zf, [appDir stringByAppendingPathComponent:rel], [prefix stringByAppendingPathComponent:rel]);
        }
    }
    ok = zipClose(zf, NULL) == ZIP_OK && ok;
    if (!ok) [fm removeItemAtPath:outPath error:NULL];
    return ok ? nil : L(@"Export failed.");
}
