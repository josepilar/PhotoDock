#import "Backup.h"
#import "Thumbnails.h"
#import "LocalPhotos.h"
#import <AssetsLibrary/AssetsLibrary.h>

@interface Backup ()
@property(nonatomic, strong) FerryAPI *api;
@property(nonatomic, strong) ALAssetsLibrary *library;
@property(nonatomic, copy) NSString *ledger;
@property(nonatomic, strong) NSMutableSet *saved;
@property(nonatomic, copy) NSArray *queue;
@property(nonatomic, strong) FerryTransfer *transfer;
@property(nonatomic, copy) NSString *staged;
@property(nonatomic) NSUInteger next, generation, failed, total;
@property(nonatomic) UIBackgroundTaskIdentifier backgroundTask;
@property(nonatomic) BOOL busy, rescan, added;
@property(nonatomic, strong) NSMutableDictionary *record;
@property(nonatomic) BOOL indexing;
@property(nonatomic) NSUInteger uploadedCount;
@end

@implementation Backup
- (instancetype)initWithAPI:(FerryAPI *)api ledger:(NSString *)path {
    if ((self = [super init])) {
        _api = api;
        _ledger = [path copy];
        _library = [ALAssetsLibrary new];
        _local = [LocalPhotos new];
        _record = [NSMutableDictionary dictionaryWithContentsOfFile:[path stringByAppendingString:@".history"]] ?: [NSMutableDictionary dictionary];
        _saved = [NSMutableSet setWithArray:[NSArray arrayWithContentsOfFile:path] ?: @[]];
        _backgroundTask = UIBackgroundTaskInvalid;
    }
    return self;
}
- (NSDictionary *)history {
    NSMutableDictionary *result = [_record mutableCopy];
    if (_busy && _queue) {
        result[@"pending"] = @(_queue.count-_next);
        result[@"failed"] = @(_failed);
    }
    result[@"busy"] = @(_busy);
    return result;
}
- (void)recordResult:(NSString *)problem pending:(NSUInteger)pending failed:(NSUInteger)failed {
    NSDate *now = [NSDate date];
    if (!problem) _record[@"success"] = now;
    _record[@"pending"] = @(pending);
    _record[@"failed"] = @(failed);
    NSMutableArray *runs = [_record[@"runs"] mutableCopy] ?: [NSMutableArray array];
    // Avoid filling the list with identical idle scans every ninety seconds.
    if (_uploadedCount || !runs.count || ![(runs[0][@"problem"] ?: @"") isEqual:(problem ?: @"")] ||
        [runs[0][@"pending"] unsignedIntegerValue]!=pending || [runs[0][@"failed"] unsignedIntegerValue]!=failed) {
        [runs insertObject:@{@"date":now,@"count":@(_uploadedCount),@"problem":problem ?: @"",
                             @"failed":@(failed),@"pending":@(pending)} atIndex:0];
        if (runs.count>12) [runs removeLastObject];
    }
    _record[@"runs"] = runs;
    [_record writeToFile:[_ledger stringByAppendingString:@".history"] atomically:YES];
}
- (void)removeStage {
    if (_staged) [[NSFileManager defaultManager] removeItemAtPath:_staged error:NULL];
    _staged = nil;
}
- (void)stop {
    _generation++;
    [_transfer cancel];
    _transfer = nil;
    _queue = nil;
    _busy = _rescan = NO;
    [self removeStage];
    [UIApplication sharedApplication].idleTimerDisabled = NO;
    if (_backgroundTask != UIBackgroundTaskInvalid) {
        [[UIApplication sharedApplication] endBackgroundTask:_backgroundTask];
        _backgroundTask = UIBackgroundTaskInvalid;
    }
}
- (void)finish:(NSString *)problem {
    BOOL again = _rescan && !problem;
    NSUInteger backed = _total - (_queue.count - _next) - _failed;
    if (!problem && _failed)
        problem = [NSString stringWithFormat:@"%lu skipped · Tap Sync to retry",(unsigned long)_failed];
    NSUInteger remaining = _queue.count-_next;
    BOOL failedTransfer = _transfer && problem && remaining>0 && ![problem isEqual:@"Waiting for home Wi-Fi."];
    [self recordResult:problem pending:remaining-failedTransfer failed:_failed+failedTransfer];
    [self stop];
    NSLog(@"PhotoDock backup %@ (%lu confirmed)", problem ?: @"complete", (unsigned long)backed);
    if (_changed) _changed(problem ?: [NSString stringWithFormat:@"%lu %@ backed up",(unsigned long)backed,
                                     backed == 1 ? @"photo" : @"photos"], -1);
    if (_added && _uploaded) _uploaded();
    if (again && [UIApplication sharedApplication].applicationState == UIApplicationStateActive)
        [self scan];
}
- (void)indexIfAllowed {
    if (!_busy && !_indexing && [ALAssetsLibrary authorizationStatus]==ALAuthorizationStatusAuthorized)
        [self enumerateForUpload:NO];
}
- (void)scan {
    if (_busy) { _rescan = YES; return; }
    [self enumerateForUpload:YES];
}
- (void)enumerateForUpload:(BOOL)upload {
    _indexing = !upload;
    _busy = upload;
    _added = NO;
    _total = _next = _failed = _uploadedCount = 0;
    NSUInteger run = ++_generation;
    if (upload && _changed) _changed(@"Checking Camera Roll…",-1);
    NSMutableArray *photos = [NSMutableArray array];
    NSMutableArray *all = [NSMutableArray array];
    NSSet *seen = [_saved copy];
    __block NSUInteger count = 0, missing = 0;
    [_library enumerateGroupsWithTypes:ALAssetsGroupSavedPhotos usingBlock:^(ALAssetsGroup *group, BOOL *stop) {
        if (group) {
            [group setAssetsFilter:[ALAssetsFilter allPhotos]];
            [group enumerateAssetsWithOptions:NSEnumerationReverse usingBlock:^(ALAsset *asset, NSUInteger index, BOOL *end) {
                if (!asset) return;
                @autoreleasepool {
                    count++;
                    NSURL *url = [asset valueForProperty:ALAssetPropertyAssetURL];
                    NSDate *date = [asset valueForProperty:ALAssetPropertyDate];
                    ALAssetRepresentation *rep = [asset defaultRepresentation];
                    if (!url || !date || rep.size <= 0 || !rep.filename.length) { missing++; return; }
                    NSString *tag = [NSString stringWithFormat:@"%@|%.3f|%lld",url.absoluteString,date.timeIntervalSince1970,rep.size];
                    NSDictionary *entry = @{@"url":url,@"tag":tag,@"date":date,@"size":@(rep.size),@"name":rep.filename};
                    [all addObject:entry];
                    if (![seen containsObject:tag]) [photos addObject:entry];
                }
            }];
        } else {
            dispatch_async(dispatch_get_main_queue(), ^{
                if (run != self.generation) return;
                self.indexing = NO;
                [self.local indexEntries:all];
                if (!upload) {
                    self.record[@"pending"] = @(photos.count);
                    return;
                }
                self.queue = photos;
                self.total = count;
                self.failed = missing;
                if (photos.count) {
                    UIApplication *app = [UIApplication sharedApplication];
                    app.idleTimerDisabled = YES;
                    self.backgroundTask = [app beginBackgroundTaskWithExpirationHandler:^{
                        if (run == self.generation) [self finish:@"Open to resume backup."];
                    }];
                }
                [self advance];
            });
        }
    } failureBlock:^(NSError *err) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (run != self.generation) return;
            self.indexing = NO;
            if (upload) [self finish:@"Allow Photos in Privacy settings."];
        });
    }];
}
- (void)skip {
    _failed++;
    _next++;
    [self advance];
}
- (void)advance {
    if (_next == _queue.count) { [self finish:nil]; return; }
    if (_changed) _changed([NSString stringWithFormat:@"Uploading %lu of %lu…",(unsigned long)_next+1,
                  (unsigned long)_queue.count], (float)_next/_queue.count);
    NSDictionary *entry = _queue[_next];
    NSUInteger run = _generation;
    [_library assetForURL:entry[@"url"] resultBlock:^(ALAsset *asset) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (run != self.generation) return;
            ALAssetRepresentation *rep = asset.defaultRepresentation;
            if (!rep || rep.size != [entry[@"size"] longLongValue] ||
                ![[asset valueForProperty:ALAssetPropertyDate] isEqual:entry[@"date"]]) {
                [self skip]; return;
            }
            NSString *boundary = [[NSUUID UUID] UUIDString];
            NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:[@"ferry-" stringByAppendingString:boundary]];
            dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT,0), ^{
                @autoreleasepool {
                    BOOL ok = FerryWritePhoto(path,boundary,rep.filename,entry[@"date"],rep.size,
                        ^NSUInteger(uint8_t *buffer, long long offset, NSUInteger length) {
                            return [rep getBytes:buffer fromOffset:offset length:length error:NULL];
                        });
                    // AssetsLibrary already supplies an upright square, even while
                    // the server is still generating derivatives of the upload.
                    NSData *tile = ok ? DockTileFromImage(asset.thumbnail) : nil;
                    dispatch_async(dispatch_get_main_queue(), ^{
                        if (run != self.generation) {
                            [[NSFileManager defaultManager] removeItemAtPath:path error:NULL]; return;
                        }
                        if (!ok) { [self skip]; return; }
                        self.staged = path;
                        self.transfer = [self.api upload:path boundary:boundary reply:^(NSDictionary *receipt, NSString *problem){
                            if (run != self.generation) return;
                            [self removeStage];
                            if (problem) {
                                if ([problem isEqual:@"Photo too large for server."] || [problem isEqual:@"Immich returned HTTP 400."]) {
                                    self.transfer = nil;
                                    [self skip]; return;
                                }
                                [self finish:problem]; return;
                            }
                            NSString *status = receipt[@"status"];
                            self.transfer = nil;
                            NSLog(@"PhotoDock upload %@",status);
                            [self.saved addObject:entry[@"tag"]];
                            if ([status isEqual:@"created"]) {
                                self.added = YES;
                                self.uploadedCount++;
                                if (self.createdPhoto && tile) self.createdPhoto(receipt[@"id"],tile);
                            }
                            self.next++;
                            if (![self.saved.allObjects writeToFile:self.ledger atomically:YES]) {
                                [self finish:@"Cannot save backup progress."]; return;
                            }
                            [self advance];
                        }];
                    });
                }
            });
        });
    } failureBlock:^(NSError *err){
        dispatch_async(dispatch_get_main_queue(), ^{ if (run == self.generation) [self skip]; });
    }];
}
@end
