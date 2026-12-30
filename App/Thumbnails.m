#import "Thumbnails.h"
#import "Device.h"
#import "TileStorage.h"
#import "Gallery.h"
#import <CommonCrypto/CommonDigest.h>

// Disk I/O, decoding and purges share one serial queue across sign-ins. A pending
// write from the previous account must never race its disconnect purge.
static dispatch_queue_t worker(void) {
    static dispatch_queue_t queue;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ queue = dispatch_queue_create("local.photoferry.tiles",DISPATCH_QUEUE_SERIAL); });
    return queue;
}

static NSString *cacheKey(NSString *uid, NSString *revision) {
    NSString *identity = [NSString stringWithFormat:@"%@/%@",uid,revision];
    NSData *bytes = [identity dataUsingEncoding:NSUTF8StringEncoding];
    unsigned char digest[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(bytes.bytes,(CC_LONG)bytes.length,digest);
    char text[sizeof(digest)*2+1];
    for (size_t i=0;i<sizeof(digest);i++) snprintf(text+i*2,3,"%02x",digest[i]);
    return [NSString stringWithUTF8String:text];
}

static NSString *uploadKey(NSString *uid) { return [@"upload:" stringByAppendingString:uid]; }

enum { CheckingDisk, Waiting, Fetching, BackingOff, Failed };
@interface TileJob : NSObject
@property(nonatomic, copy) NSString *uid, *key;
@property(nonatomic) NSUInteger state, retries;
@property(nonatomic, strong) FerryTransfer *request;
@property(atomic) BOOL cancelled;
@end
@implementation TileJob
@end

@interface Thumbnails ()
@property(nonatomic, strong) FerryAPI *api;
@property(nonatomic, strong) TileStorage *storage;
@property(nonatomic, strong) NSCache *memory;
@property(nonatomic, strong) NSMutableDictionary *keys, *jobs;
@property(nonatomic, copy) NSArray *order;
@property(nonatomic) NSUInteger visibleCount;
@property(nonatomic) NSTimeInterval firstStart;
@property(nonatomic) NSUInteger diskHits, downloads;
@property(nonatomic) NSUInteger diskLimit;
@property(nonatomic) NSTimeInterval conserveUntil;
@property(nonatomic) BOOL offline, lowMemory;
@end

@implementation Thumbnails
- (instancetype)initWithAPI:(FerryAPI *)api directory:(NSString *)directory {
    if ((self = [super init])) {
        _api = api;
        _storage = [[TileStorage alloc] initWithDirectory:directory];
        [self setDiskLimitMB:DockCacheLimitMB([NSUserDefaults standardUserDefaults])];
        _keys = [NSMutableDictionary dictionary];
        _jobs = [NSMutableDictionary dictionary];
        _memory = [NSCache new];
        _lowMemory = DockLowMemory();
        _memory.countLimit = _lowMemory ? 32 : 72;
        _memory.totalCostLimit = DockBytes * _memory.countLimit;
    }
    return self;
}
- (void)setDiskLimitMB:(NSUInteger)megabytes {
    _diskLimit = megabytes;
    TileStorage *storage = _storage;
    dispatch_async(worker(), ^{
        @autoreleasepool {
            [storage resizeToMB:megabytes];
            NSLog(@"PhotoDock thumbnail cache: %.1f MB used, %lu MB limit",
                storage.usedBytes/(double)DockBytesPerMB,(unsigned long)megabytes);
        }
    });
}
- (void)restoreGallery:(void (^)(Gallery *))reply {
    TileStorage *storage = _storage;
    dispatch_async(worker(), ^{
        @autoreleasepool {
            Gallery *gallery = [Gallery restore:[storage read:@"gallery"] available:^BOOL(NSString *uid,NSString *rev) {
                return [storage contains:cacheKey(uid,rev)];
            }];
            dispatch_async(dispatch_get_main_queue(), ^{ reply(gallery); });
        }
    });
}
- (void)storeGallery:(Gallery *)gallery {
    if (!_diskLimit) return;
    TileStorage *storage = _storage;
    dispatch_async(worker(), ^{
        @autoreleasepool {
            // Keep the current page plus rows which still have cached tiles.
            Gallery *stored = gallery.next ? [Gallery restore:[storage read:@"gallery"] available:^BOOL(NSString *uid,NSString *rev) {
                return [storage contains:cacheKey(uid,rev)];
            }] : nil;
            Gallery *combined = [gallery keepingCachedTail:stored];
            NSUInteger count = gallery.ids.count;
            __block NSUInteger position = 0;
            NSData *data = [combined archiveIncluding:^BOOL(NSString *uid,NSString *rev) {
                return ++position<=40 || position+40>count || [storage contains:cacheKey(uid,rev)];
            }];
            [storage write:data forKey:@"gallery"];
        }
    });
}
- (void)clearDisk:(void (^)(void))completion {
    [self show:@[] ahead:@[]];
    [_memory removeAllObjects];
    TileStorage *storage = _storage;
    NSUInteger limit = _diskLimit;
    dispatch_async(worker(), ^{
        [storage resizeToMB:0];
        [storage resizeToMB:limit];
        dispatch_async(dispatch_get_main_queue(), completion);
    });
}
- (void)setOffline:(BOOL)offline {
    if (_offline==offline) return;
    _offline = offline;
    for (TileJob *job in _jobs.allValues) [self cancel:job];
}
- (void)diskUsage:(void (^)(unsigned long long))reply {
    TileStorage *storage = _storage;
    dispatch_async(worker(), ^{
        unsigned long long bytes = storage.usedBytes;
        dispatch_async(dispatch_get_main_queue(), ^{ reply(bytes); });
    });
}
- (void)updateVersions:(NSDictionary *)versions replacing:(BOOL)replace {
    if (replace) [_keys removeAllObjects];
    for (NSString *uid in versions) {
        NSString *revision = versions[uid];
        // Omit cross-launch caching if an older server has no revision metadata.
        _keys[uid] = revision.length ? cacheKey(uid,revision) : [[NSUUID UUID] UUIDString];
    }
    for (TileJob *job in _jobs.allValues) {
        if (job.state==Failed || ![job.key isEqual:_keys[job.uid]]) [self cancel:job];
    }
}
- (void)rememberUpload:(NSString *)uid pixels:(NSData *)pixels {
    if (!uid.length || pixels.length!=DockBytes) return;
    // Never persist a Camera Roll fallback under a server revision. It shares
    // the existing memory budget and only appears for the acknowledged ID.
    [_memory setObject:pixels forKey:uploadKey(uid) cost:pixels.length];
    if (_keys[uid] && _loaded) _loaded(uid,[self cached:uid]);
}
- (NSData *)cached:(NSString *)uid {
    NSString *key = _keys[uid];
    if (!key) return nil;
    return [_memory objectForKey:key] ?: [_memory objectForKey:uploadKey(uid)];
}
- (void)readTile:(NSString *)uid reply:(void (^)(NSData *))reply {
    NSString *key = _keys[uid];
    NSData *cached = [self cached:uid];
    if (!key || cached) { reply(cached); return; }
    dispatch_async(worker(), ^{
        NSData *pixels = [self.storage read:key];
        dispatch_async(dispatch_get_main_queue(), ^{
            reply([self.keys[uid] isEqual:key] && pixels.length==DockBytes ? pixels : nil);
        });
    });
}
- (void)cancel:(TileJob *)job {
    job.cancelled = YES;
    [job.request cancel];
    [_jobs removeObjectForKey:job.uid];
}
- (void)releaseMemory {
    _conserveUntil = [NSDate timeIntervalSinceReferenceDate]+60;
    _memory.countLimit = 24;
    [_memory removeAllObjects];
    if (_order.count>_visibleCount) {
        _order = [_order subarrayWithRange:NSMakeRange(0,_visibleCount)];
        for (TileJob *job in _jobs.allValues) if (![_order containsObject:job.uid]) [self cancel:job];
    }
}
- (void)stopClearingDisk:(BOOL)clear {
    [self show:@[] ahead:@[]];
    [_memory removeAllObjects];
    _loaded = nil;
    if (clear) [self setDiskLimitMB:0];
}
- (void)complete:(TileJob *)job pixels:(NSData *)pixels {
    if (job.cancelled) return;
    if (pixels) {
        [_memory removeObjectForKey:uploadKey(job.uid)];
        [_memory setObject:pixels forKey:job.key cost:pixels.length];
        [_jobs removeObjectForKey:job.uid];
    } else job.state = Failed;
    if (_loaded) _loaded(job.uid,pixels ?: [self cached:job.uid]);
    [self pump];
}
- (void)retryThumbnail:(TileJob *)job {
    if (job.cancelled) return;
    if (job.retries>=5) { [self complete:job pixels:nil]; return; }
    // The asset can appear in search before its thumbnail is ready. Retry
    // just this GET after 1, 2, 4, 8 and 16 seconds without occupying a slot.
    int64_t delay = (1LL << job.retries++) * NSEC_PER_SEC;
    job.state = BackingOff;
    __weak Thumbnails *weak = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,delay),dispatch_get_main_queue(), ^{
        Thumbnails *tiles = weak;
        if (!tiles || job.cancelled || tiles.jobs[job.uid]!=job) return;
        job.state = Waiting;
        [tiles pump];
    });
    [self pump];
}
- (void)checkDisk:(TileJob *)job {
    dispatch_async(worker(), ^{
        @autoreleasepool {
            if (job.cancelled) return;
            NSData *pixels = [self.storage read:job.key];
            dispatch_async(dispatch_get_main_queue(), ^{
                if (job.cancelled) return;
                if (pixels.length==DockBytes) {
                    NSUInteger index = [self.order indexOfObject:job.uid];
                    if (index < self.visibleCount) self.diskHits++;
                    [self complete:job pixels:pixels];
                } else {
                    job.state = Waiting;
                    [self pump];
                }
            });
        }
    });
}
- (void)fetch:(TileJob *)job {
    job.state = Fetching;
    _downloads++;
    job.request = [_api photo:job.uid preview:NO reply:^(NSData *data,NSString *problem) {
        NSInteger status = job.request.status;
        job.request = nil;
        if (!data.length) {
            if (status==404 || status==400 || status==202 || status>=500 || (data && !problem))
                [self retryThumbnail:job];
            else [self complete:job pixels:nil];
            return;
        }
        dispatch_async(worker(), ^{
            @autoreleasepool {
                if (job.cancelled) return;
                NSData *pixels = DockThumbnailPixels(data);
                dispatch_async(dispatch_get_main_queue(), ^{
                    if (!pixels && [self.memory objectForKey:uploadKey(job.uid)]) [self retryThumbnail:job];
                    else [self complete:job pixels:pixels];
                });
                if (pixels && !job.cancelled && job.key.length==CC_SHA256_DIGEST_LENGTH*2) [self.storage write:pixels forKey:job.key];
            }
        });
    }];
}
- (void)pump {
    // Only prefetch after the visible grid is ready.
    NSUInteger limit = _lowMemory ? 2 : 4;
    NSUInteger busy = 0;
    for (TileJob *job in _jobs.allValues) if (job.state==Fetching) busy++;
    BOOL loading = NO;
    NSUInteger failed = 0;
    NSUInteger requests = _downloads;
    for (NSUInteger i=0;i<_order.count;i++) {
        if (i==_visibleCount && loading) break;
        TileJob *job = _jobs[_order[i]];
        if (!job || job.state==BackingOff) continue;
        if (job.state==Failed) { if (i<_visibleCount) failed++; continue; }
        if (i<_visibleCount) loading = YES;
        if (job.state==Waiting && _offline) { job.state = Failed; continue; }
        if (job.state==Waiting && busy < (i<_visibleCount ? limit : limit/2)) {
            [self fetch:job];
            busy++;
        }
    }
    if (!loading && _firstStart>0 && _visibleCount) {
        NSLog(@"PhotoDock grid: %lu visible in %.0f ms, %lu disk hits, %lu requests, %lu failed",
            (unsigned long)_visibleCount,1000*([NSDate timeIntervalSinceReferenceDate]-_firstStart),
            (unsigned long)_diskHits,(unsigned long)requests,(unsigned long)failed);
        _firstStart = -1;
    }
}
- (void)show:(NSArray *)visible ahead:(NSArray *)ahead {
    if (_conserveUntil>[NSDate timeIntervalSinceReferenceDate]) ahead = @[];
    else {
        if (_conserveUntil) { _memory.countLimit = _lowMemory ? 32 : 72; _conserveUntil = 0; }
        if (_lowMemory && ahead.count>4) ahead = [ahead subarrayWithRange:NSMakeRange(0,4)];
    }
    if (_firstStart==0 && visible.count) _firstStart = [NSDate timeIntervalSinceReferenceDate];
    _order = [visible arrayByAddingObjectsFromArray:ahead];
    _visibleCount = visible.count;
    for (TileJob *job in _jobs.allValues) if (![_order containsObject:job.uid]) [self cancel:job];
    for (NSString *uid in _order) {
        if (_jobs[uid] || !_keys[uid] || [_memory objectForKey:_keys[uid]]) continue;
        TileJob *job = [TileJob new];
        job.uid = uid;
        job.key = _keys[uid];
        _jobs[uid] = job;
        if (job.key.length==CC_SHA256_DIGEST_LENGTH*2) [self checkDisk:job];
        else job.state = Waiting;
    }
    [self pump];
}
@end
