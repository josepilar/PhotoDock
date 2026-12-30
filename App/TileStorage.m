#import "TileStorage.h"
#import <sys/stat.h>
#import <unistd.h>
#import <errno.h>

NSString *const DockCacheLimitKey = @"thumbnailCacheMB";

NSUInteger DockCacheLimitMB(NSUserDefaults *prefs) {
    id stored = [prefs objectForKey:DockCacheLimitKey];
    if (![stored isKindOfClass:[NSNumber class]] || [stored integerValue]<0) return DockDefaultCacheMB;
    return MIN([stored unsignedIntegerValue],(NSUInteger)DockMaximumCacheMB);
}

// Count at least the payload size, plus any extra filesystem block allocation.
static unsigned long long cost(struct stat *info) {
    return MAX(info->st_size, info->st_blocks * 512LL);
}

@implementation TileStorage {
    NSString *_directory;
    NSMutableOrderedSet *_oldestFirst;
    NSMutableDictionary *_sizes;
    unsigned long long _limit;
}
- (instancetype)initWithDirectory:(NSString *)directory {
    if ((self=[super init])) _directory = [directory copy];
    return self;
}
- (void)indexFiles {
    _oldestFirst = [NSMutableOrderedSet orderedSet];
    _sizes = [NSMutableDictionary dictionary];
    _usedBytes = 0;
    NSMutableDictionary *dates = [NSMutableDictionary dictionary];
    NSFileManager *fm = [NSFileManager defaultManager];
    NSArray *files = [fm contentsOfDirectoryAtPath:_directory error:NULL];
    if (!files && [fm fileExistsAtPath:_directory]) {
        _oldestFirst = nil; // Don't write into a directory we couldn't measure.
        return;
    }
    for (NSString *key in files) {
        struct stat info;
        NSString *path = [_directory stringByAppendingPathComponent:key];
        if (lstat(path.fileSystemRepresentation,&info) || !S_ISREG(info.st_mode)) continue;
        _sizes[key] = @(cost(&info));
        _usedBytes += cost(&info);
        dates[key] = @(info.st_mtimespec.tv_sec + info.st_mtimespec.tv_nsec * 1.e-9);
        [_oldestFirst addObject:key];
    }
    [_oldestFirst sortUsingComparator:^NSComparisonResult(NSString *a,NSString *b){
        return [dates[a] compare:dates[b]];
    }];
}
- (void)forget:(NSString *)key {
    _usedBytes -= [_sizes[key] unsignedLongLongValue];
    [_sizes removeObjectForKey:key];
    [_oldestFirst removeObject:key];
}
- (BOOL)trimTo:(unsigned long long)budget {
    while (_usedBytes>budget && _oldestFirst.count) {
        NSString *key = [_oldestFirst objectAtIndex:0];
        if ([key isEqual:@"gallery"] && _oldestFirst.count>1) key = [_oldestFirst objectAtIndex:1];
        NSString *path = [_directory stringByAppendingPathComponent:key];
        if (unlink(path.fileSystemRepresentation) && errno!=ENOENT) {
            _oldestFirst = nil;
            return NO;
        }
        [self forget:key];
    }
    return _usedBytes<=budget;
}
- (void)resizeToMB:(NSUInteger)megabytes {
    [self resizeToBytes:MIN(megabytes,(NSUInteger)DockMaximumCacheMB) * DockBytesPerMB];
}
- (void)resizeToBytes:(NSUInteger)bytes {
    _limit = bytes;
    if (!_limit) {
        [[NSFileManager defaultManager] removeItemAtPath:_directory error:NULL];
        _oldestFirst = nil;
        _sizes = nil;
        _usedBytes = 0;
        return;
    }
    if (!_oldestFirst) [self indexFiles];
    [self trimTo:_limit];
}
- (BOOL)contains:(NSString *)key { return _limit && _sizes[key]!=nil; }
- (NSData *)read:(NSString *)key {
    if (!_limit) return nil;
    NSData *pixels = [NSData dataWithContentsOfFile:[_directory stringByAppendingPathComponent:key]];
    if (_sizes[key]) {
        if (pixels) {
            [_oldestFirst removeObject:key];
            [_oldestFirst addObject:key];
        } else if (![[NSFileManager defaultManager] fileExistsAtPath:[_directory stringByAppendingPathComponent:key]]) {
            [self forget:key];
        }
    }
    return pixels;
}
- (void)write:(NSData *)pixels forKey:(NSString *)key {
    if (!pixels.length || pixels.length>_limit) return;
    if (!_oldestFirst) [self indexFiles];
    if (!_oldestFirst) return;
    if (!_sizes.count) {
        if (![[NSFileManager defaultManager] createDirectoryAtPath:_directory withIntermediateDirectories:YES
                                                   attributes:@{NSFilePosixPermissions:@0700} error:NULL]) return;
        [[NSURL fileURLWithPath:_directory] setResourceValue:@YES forKey:NSURLIsExcludedFromBackupKey error:NULL];
    }
    if (!_sizes[key] && ![self trimTo:_limit-pixels.length]) return;
    NSString *path = [_directory stringByAppendingPathComponent:key];
    NSDataWritingOptions options = NSDataWritingAtomic;
#if TARGET_OS_IPHONE
    options |= NSDataWritingFileProtectionComplete;
#endif
    struct stat info;
    if (![pixels writeToFile:path options:options error:NULL] || lstat(path.fileSystemRepresentation,&info)) {
        _oldestFirst = nil; // The OS may have purged Library/Caches.
        return;
    }
    [self forget:key];
    [_oldestFirst addObject:key];
    _sizes[key] = @(cost(&info));
    _usedBytes += cost(&info);
    [self trimTo:_limit];
}
@end
