#import "Thumbnails.h"
#import "ProbeMemory.h"
#import "TileStorage.h"
#import "Gallery.h"
#import <sys/stat.h>
#import <webp/encode.h>

static void check(BOOL ok, NSString *msg) {
    if (!ok) { fprintf(stderr,"%s\n",msg.UTF8String); exit(1); }
}
static void until(BOOL (^done)(void)) {
    NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:8];
    while (!done() && limit.timeIntervalSinceNow>0)
        CFRunLoopRunInMode(kCFRunLoopDefaultMode,0.003,false);
    check(done(),@"Tile test timed out");
}
static NSData *makeWebP(void) {
    // A red center square with blue left and right edges. Cropping should remove both edges.
    uint8_t rgb[400*250*3];
    for (int i=0; i<400*250; i++) {
        BOOL red = i%400>=70 && i%400<330;
        rgb[3*i] = red ? 255 : 0;
        rgb[3*i+1] = i%67;
        rgb[3*i+2] = red ? 0 : 255;
    }
    uint8_t *bytes = NULL;
    size_t size = WebPEncodeRGB(rgb,400,250,400*3,85,&bytes);
    NSData *data = [NSData dataWithBytes:bytes length:size];
    WebPFree(bytes);
    return data;
}
@interface TestTransfer : FerryTransfer
@property(nonatomic) BOOL stopped;
@property(nonatomic) NSInteger code;
@end
@implementation TestTransfer
- (NSInteger)status { return _code; }
- (void)cancel { _stopped = YES; }
@end

@interface Fixture : FerryAPI
@property(nonatomic, strong) NSMutableArray *requests;
@property(nonatomic, strong) NSData *fixture;
@property(nonatomic, strong) NSMutableDictionary *responses;
@property(nonatomic) int active, peak;
@end
@implementation Fixture
- (FerryTransfer *)photo:(NSString *)uid preview:(BOOL)preview reply:(FerryReply)reply {
    check(!preview,@"Grid requested a preview");
    [_requests addObject:uid];
    TestTransfer *task = [TestTransfer new];
    NSMutableArray *codes = _responses[uid];
    task.code = codes.count ? [codes[0] integerValue] : 200;
    if (codes.count) [codes removeObjectAtIndex:0];
    self.active++;
    self.peak = MAX(self.peak,self.active);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,10*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
        self.active--;
        if (task.stopped) return;
        if (task.code>=400) reply(nil,@"Unavailable");
        else if (task.code==202) reply([NSData data],nil);
        else reply(self.fixture,nil);
    });
    return task;
}
@end

static void testLowMemory(NSData *encoded) {
    simulatedMB = 256;
    Fixture *api = [Fixture new];
    api.fixture = encoded;
    api.requests = [NSMutableArray array];
    NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
    Thumbnails *tiles = [[Thumbnails alloc] initWithAPI:api directory:dir];
    [tiles setDiskLimitMB:0];
    NSCache *memory = [tiles valueForKey:@"memory"];
    check(memory.countLimit==32 && memory.totalCostLimit==32*DockBytes,@"Compact RAM cache");
    NSArray *visible = @[@"a",@"b",@"c",@"d"];
    NSArray *ahead = @[@"e",@"f",@"g",@"h",@"i",@"j",@"k",@"l"];
    NSMutableDictionary *versions = [NSMutableDictionary dictionary];
    for (NSString *uid in [visible arrayByAddingObjectsFromArray:ahead]) versions[uid]=@"1";
    [tiles updateVersions:versions replacing:YES];
    [tiles show:visible ahead:ahead];
    until(^BOOL{ return [tiles cached:@"h"]!=nil; });
    check(api.peak==2 && api.requests.count==8 && ![tiles cached:@"i"],@"Compact prefetch limits");
    [tiles releaseMemory];
    check(memory.countLimit==24,@"Memory warning handling");
    [tiles setValue:@1 forKey:@"conserveUntil"];
    [tiles show:@[] ahead:@[]];
    check(memory.countLimit==32,@"Lost compact policy after memory warning");
    [tiles stopClearingDisk:YES];
    simulatedMB = 512;
    puts("Compact tile cache, prefetch, concurrency and memory warning recovery passed.");
}

static void testFreshUploads(NSData *encoded) {
    Fixture *api = [Fixture new];
    api.requests = [NSMutableArray array];
    api.fixture = encoded;
    api.responses = [@{@"new":[@[@404,@202] mutableCopy],@"gone":[@[@404] mutableCopy],
                       @"denied":[@[@403] mutableCopy],@"other":[@[@500] mutableCopy]} mutableCopy];
    NSString *folder = [NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
    Thumbnails *tiles = [[Thumbnails alloc] initWithAPI:api directory:folder];
    NSData *server = DockThumbnailPixels(encoded);
    NSData *local = DockThumbnailPixels([NSData dataWithContentsOfFile:@"Artwork/PhotoDock.png"]);
    CGImageRef asset = DockCreateThumbnail(local);
    NSData *square = DockTileFromImage(asset);
    CGImageRelease(asset);
    check([square isEqual:local] && ![local isEqual:server],@"Camera Roll square was distorted");
    [tiles rememberUpload:@"new" pixels:square];
    [tiles rememberUpload:@"gone" pixels:square];
    check(![tiles cached:@"new"],@"Local image appeared before Immich listed it");
    NSDictionary *versions = @{@"new":@"1",@"gone":@"2",@"denied":@"3",@"other":@"4",@"ahead":@"5"};
    [tiles updateVersions:versions replacing:YES];
    check([[tiles cached:@"new"] isEqual:local] && ![tiles cached:@"other"],@"Wrong immediate upload tile");
    NSMutableDictionary *shown = [NSMutableDictionary dictionary];
    tiles.loaded = ^(NSString *uid,NSData *pixels) {
        if ([uid isEqual:@"new"]) check(pixels!=nil,@"Temporary failure erased local image");
        shown[uid] = pixels ?: NSNull.null;
    };
    [tiles show:@[@"new",@"gone",@"other",@"denied"] ahead:@[@"ahead"]];
    until(^BOOL{ return shown[@"ahead"]!=nil; });
    check([[tiles cached:@"new"] isEqual:local],@"Local tile lost during server processing");
    [tiles show:@[@"new",@"other",@"denied"] ahead:@[]];
    [tiles show:@[@"new",@"other",@"denied"] ahead:@[]];
    until(^BOOL{ return [shown[@"new"] isEqual:server] && [shown[@"other"] isEqual:server]; });
    NSCountedSet *counts = [[NSCountedSet alloc] initWithArray:api.requests];
    check([counts countForObject:@"new"]==3 && [counts countForObject:@"other"]==2,@"Missing or duplicate retry");
    check([counts countForObject:@"gone"]==1 && [counts countForObject:@"denied"]==1,@"Retried canceled or forbidden tile");
    [tiles stopClearingDisk:NO];
    [api.requests removeAllObjects];
    Thumbnails *restart = [[Thumbnails alloc] initWithAPI:api directory:folder];
    [restart updateVersions:versions replacing:YES];
    [restart show:@[@"new",@"gone"] ahead:@[]];
    until(^BOOL{ return [restart cached:@"new"] && [restart cached:@"gone"]; });
    check([[restart cached:@"new"] isEqual:server] && [api.requests isEqual:@[@"gone"]],@"Fallback leaked to disk or server tile not saved");
    [restart stopClearingDisk:YES];
    until(^BOOL{ return ![NSFileManager.defaultManager fileExistsAtPath:folder]; });
    puts("Camera Roll fallback, delayed Immich thumbnail, replacement, cancellation and restart passed.");
}

static void testOfflineIndex(NSData *encoded) {
    Fixture *api = [Fixture new];
    api.fixture = encoded;
    api.requests = [NSMutableArray array];
    NSString *folder = [NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
    NSString *one = NSUUID.UUID.UUIDString, *two = NSUUID.UUID.UUIDString, *unseen = NSUUID.UUID.UUIDString;
    NSDictionary *page = @{@"ids":@[one,two,unseen],@"versions":@{one:@"1",two:@"2",unseen:@"3"},
                           @"details":@{one:@{@"model":@"iPhone 4"}}};
    Gallery *gallery = [[Gallery new] merging:page append:NO preserveTail:NO];
    Thumbnails *tiles = [[Thumbnails alloc] initWithAPI:api directory:folder];
    [tiles updateVersions:gallery.versions replacing:YES];
    [tiles storeGallery:gallery];
    [tiles show:@[one,two] ahead:@[]];
    until(^BOOL{ return [tiles cached:one] && [tiles cached:two]; });
    [tiles stopClearingDisk:NO];
    Thumbnails *restored = [[Thumbnails alloc] initWithAPI:api directory:folder];
    [restored setOffline:YES];
    __block Gallery *offline = nil;
    [restored restoreGallery:^(Gallery *value){ offline = value; }];
    until(^BOOL{ return offline!=nil; });
    check([offline.ids isEqual:@[one,two]] && [offline.details[one][@"model"] isEqual:@"iPhone 4"],@"Offline index contains missing tiles");
    [restored updateVersions:gallery.versions replacing:YES];
    [restored show:@[one,unseen] ahead:@[]];
    __block BOOL read = NO;
    [restored readTile:two reply:^(NSData *pixels){ read = pixels.length==DockBytes; }];
    until(^BOOL{ return read && [restored cached:one]; });
    check(api.requests.count==2,@"Offline browsing contacted server");
    __block BOOL cleared = NO;
    [restored clearDisk:^{ cleared = YES; }];
    until(^BOOL{ return cleared; });
    check(![restored cached:one] && ![NSFileManager.defaultManager fileExistsAtPath:folder],@"Clear Cache left files or in-memory images");
    [restored setOffline:NO];
    [restored releaseMemory];
    [restored show:@[two] ahead:@[one]];
    until(^BOOL{ return [restored cached:two]!=nil; });
    check(api.requests.count==3 && [api.requests.lastObject isEqual:two],@"Low memory did not suspend prefetch");
    __block BOOL reenabled = NO;
    [restored diskUsage:^(unsigned long long bytes){ reenabled = bytes>=DockBytes; }];
    until(^BOOL{ return reenabled; });
    [restored stopClearingDisk:YES];
    until(^BOOL{ return ![NSFileManager.defaultManager fileExistsAtPath:folder]; });
    puts("Offline restart, disk viewing, no network, clear without disabling, and memory pressure passed.");
}
static unsigned long long measured(NSString *directory) {
    unsigned long long sum = 0;
    for (NSString *name in [NSFileManager.defaultManager contentsOfDirectoryAtPath:directory error:NULL]) {
        struct stat st;
        check(!stat([directory stringByAppendingPathComponent:name].fileSystemRepresentation,&st),@"Cannot measure tile");
        sum += MAX(st.st_size,st.st_blocks * 512LL);
    }
    return sum;
}
static void testLimit(NSData *tile) {
    NSString *suite = [@"local.photodock.tests." stringByAppendingString:NSUUID.UUID.UUIDString];
    NSUserDefaults *prefs = [[NSUserDefaults alloc] initWithSuiteName:suite];
    check(DockCacheLimitMB(prefs)==100,@"Default must be 100 MB");
    [prefs setInteger:45 forKey:DockCacheLimitKey];
    [prefs synchronize];
    prefs = [[NSUserDefaults alloc] initWithSuiteName:suite];
    check(DockCacheLimitMB(prefs)==45,@"Limit did not persist");
    [prefs setInteger:0 forKey:DockCacheLimitKey];
    check(DockCacheLimitMB(prefs)==0,@"Off treated as unset");
    [prefs setInteger:-1 forKey:DockCacheLimitKey];
    check(DockCacheLimitMB(prefs)==100,@"Invalid preference");
    [prefs setInteger:1000 forKey:DockCacheLimitKey];
    check(DockCacheLimitMB(prefs)==500,@"Upper bound");
    [prefs removePersistentDomainForName:suite];

    NSString *folder = [NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
    TileStorage *store = [[TileStorage alloc] initWithDirectory:folder];
    [store resizeToMB:DockCacheLimitMB(prefs)];
    for (int i=0;i<1120;i++) {
        @autoreleasepool {
            [store write:tile forKey:[NSString stringWithFormat:@"tile-%d",i]];
            check(store.usedBytes<=100000000,@"Exceeded 100 MB");
        }
    }
    check(store.usedBytes==measured(folder) && store.usedBytes>99000000,@"Unexpected disk allocation");
    check(![store read:@"tile-0"] && [store read:@"tile-1119"],@"Eviction order");
    unsigned long long prior = store.usedBytes;
    [store write:tile forKey:@"tile-1119"];
    check(prior==store.usedBytes,@"Overwrite counted twice");
    store = [[TileStorage alloc] initWithDirectory:folder];
    [store resizeToMB:25];
    check(store.usedBytes==measured(folder) && store.usedBytes<=25000000 && store.usedBytes>24000000,@"Restart shrink");
    [store resizeToMB:5];
    check(store.usedBytes==measured(folder) && store.usedBytes<=5000000 && store.usedBytes>4800000,@"Live shrink");
    [store resizeToMB:0];
    [store write:tile forKey:@"disabled"];
    check(!store.usedBytes && ![store read:@"disabled"] && ![NSFileManager.defaultManager fileExistsAtPath:folder],@"Disabled cache wrote to disk");
    [store resizeToMB:500];
    [store write:tile forKey:@"enabled"];
    check([[store read:@"enabled"] isEqual:tile],@"Re-enable failed");
    [store resizeToMB:0];
    puts("Default, saved limit, 100 MB eviction, restart, live resize, Off and re-enable passed.");
}
int main(void) {
    @autoreleasepool {
        Fixture *api = [Fixture new];
        api.fixture = makeWebP();
        testLowMemory(api.fixture);
        testFreshUploads(api.fixture);
        testOfflineIndex(api.fixture);
        api.requests = [NSMutableArray array];
        NSData *bgra = DockThumbnailPixels(api.fixture);
        check(bgra.length==90000,@"WebP output size");
        testLimit(bgra);
        const uint8_t *colors = bgra.bytes;
        for (int offset=0;offset<DockBytes;offset+=4*149) {
            check(colors[offset+2]>200 && colors[offset]<40 && colors[offset+3]==255, @"WebP crop or channel order");
        }
        CGImageRef image = DockCreateThumbnail(bgra);
        check(image && CGImageGetWidth(image)==150 && CGImageGetHeight(image)==150,@"Wrong display size");
        CGImageRelease(image);
        check(!DockThumbnailPixels([@"broken" dataUsingEncoding:NSUTF8StringEncoding]),@"Accepted invalid bytes");
        check(DockThumbnailPixels([NSData dataWithContentsOfFile:@"Artwork/PhotoDock.png"]).length==DockBytes,@"ImageIO path");
        NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
        NSMutableDictionary *versions = [NSMutableDictionary dictionary];
        NSMutableArray *ids = [NSMutableArray array];
        for (int i=0;i<135;i++) {
            NSString *uid = NSUUID.UUID.UUIDString;
            versions[uid] = @"revision-1";
            [ids addObject:uid];
        }
        NSArray *visible = [ids subarrayWithRange:NSMakeRange(0,20)];
        NSArray *next = [ids subarrayWithRange:NSMakeRange(20,8)];
        NSMutableSet *delivered = [NSMutableSet set];
        void (^record)(NSString *,NSData *) = ^(NSString *uid,NSData *pixels) {
            check(pixels.length==DockBytes,@"Missing tile data");
            [delivered addObject:uid];
        };
        Thumbnails *cold = [[Thumbnails alloc] initWithAPI:api directory:dir];
        cold.loaded = record;
        [cold updateVersions:versions replacing:YES];
        [cold show:visible ahead:next];
        [cold show:visible ahead:next];
        until(^BOOL{ return delivered.count==28; });
        check(api.requests.count==28 && api.peak<=4 && api.peak>=2,@"Duplicate or unbounded transfers");
        check([[api.requests subarrayWithRange:NSMakeRange(0,20)] isEqual:visible],@"Prefetch displaced visible tiles");
        [cold show:next ahead:@[]];
        check(api.requests.count==28 && [cold cached:next[0]],@"Prefetched tiles missing");
        [cold stopClearingDisk:NO];

        [delivered removeAllObjects];
        Thumbnails *warm = [[Thumbnails alloc] initWithAPI:api directory:dir];
        warm.loaded = record;
        [warm updateVersions:versions replacing:YES];
        [warm show:visible ahead:@[]];
        until(^BOOL{ return delivered.count==20; });
        check(api.requests.count==28,@"Restart downloaded cached tiles");
        [warm updateVersions:@{ids[0]:@"revision-2"} replacing:NO];
        [warm show:visible ahead:@[]];
        until(^BOOL{ return [warm cached:ids[0]]!=nil; });
        check(api.requests.count==29 && [api.requests.lastObject isEqual:ids[0]],@"Edit invalidation failed");

        [warm show:@[ids[29]] ahead:@[]];
        until(^BOOL{ return [api.requests.lastObject isEqual:ids[29]]; });
        [warm show:@[ids[30]] ahead:@[]];
        until(^BOOL{ return [warm cached:ids[30]]!=nil; });
        check(![delivered containsObject:ids[29]],@"A recycled tile got a stale response");
        [warm show:[ids subarrayWithRange:NSMakeRange(31,104)] ahead:@[]];
        until(^BOOL{ return [warm cached:ids[134]]!=nil; });
        [warm setDiskLimitMB:5];
        __block BOOL trimmed = NO;
        [warm diskUsage:^(unsigned long long used) {
            check(used>4800000 && used<=5000000 && used==measured(dir),@"Limit not applied to existing tiles");
            trimmed = YES;
        }];
        until(^BOOL{ return trimmed; });
        [warm stopClearingDisk:NO];

        Thumbnails *other = [[Thumbnails alloc] initWithAPI:api directory:[dir stringByAppendingString:@"-other"]];
        [other updateVersions:versions replacing:YES];
        NSUInteger prior = api.requests.count;
        [other show:@[ids[134]] ahead:@[]];
        until(^BOOL{ return [other cached:ids[134]]!=nil; });
        check(api.requests.count==prior+1,@"Wrong account shared cached images");
        [other setDiskLimitMB:0];
        [other show:@[ids[100]] ahead:@[]];
        until(^BOOL{ return [other cached:ids[100]]!=nil; });
        check(![NSFileManager.defaultManager fileExistsAtPath:[dir stringByAppendingString:@"-other"]],@"Off must still load into memory only");
        [other stopClearingDisk:YES];
        [warm stopClearingDisk:YES];
        until(^BOOL{ return ![NSFileManager.defaultManager fileExistsAtPath:dir]; });
        puts("WebP crop, PNG decode, priority, request coalescing, cancellation, restart, edits, account isolation, storage limit and logout passed.");
    }
    return 0;
}
