#import "Preview.h"
#import "TileStorage.h"
#import <sys/stat.h>
#import "ProbeMemory.h"
#import <ImageIO/ImageIO.h>
#import <webp/encode.h>

static void check(BOOL ok, NSString *msg) {
    if (!ok) { fprintf(stderr,"%s\n",msg.UTF8String); exit(1); }
}

static void checkGeometry(void) {
    CGSize portrait = CGSizeMake(320,480), landscape = CGSizeMake(480,320);
    CGSize photo = DockFitSize(CGSizeMake(1600,1200),portrait);
    check(CGSizeEqualToSize(photo,CGSizeMake(320,240)),@"Wide preview does not fit portrait");
    check(CGSizeEqualToSize(DockFitSize(CGSizeMake(1200,1600),landscape),CGSizeMake(240,320)),@"Tall preview does not fit landscape");
    check(CGSizeEqualToSize(DockFitSize(CGSizeMake(960,1440),portrait),portrait),@"Full-screen preview incorrectly inset");
    CGRect center = DockZoomRect(photo,portrait,CGPointMake(160,120));
    check(CGRectEqualToRect(center,CGRectMake(80,0,160,240)),@"Double tap should fill the screen");
    CGRect edge = DockZoomRect(photo,portrait,CGPointMake(-15,340));
    check(CGRectEqualToRect(edge,CGRectMake(0,0,160,240)),@"Tap near the edge went past the image");
    check(DockZoomRect(portrait,portrait,CGPointZero).size.width==160,@"A matching aspect ratio must still zoom");
    check(DockZoomRect(CGSizeMake(320,10),portrait,CGPointZero).size.width==80,@"Panorama zoom exceeded 4x");
    CGSize screens[] = {{320,480}, {320,568}, {375,667}, {414,736}};
    for (NSUInteger display=0; display<4; display++) {
        CGSize screen = screens[display];
        CGFloat side = DockTileSide(screen.width);
        NSUInteger columns = (NSUInteger)floor((screen.width-4)/(side+4));
        check(columns==(display<2 ? 4 : 5),@"Grid column count changed");
        check(DockInsertedHeight(columns*3,screen.width)==3*(side+4),@"Refresh moved the grid");
        check(DockInsertedHeight(1,screen.width)==0,@"One upload should not scroll a full row");
        check(side*columns+4*(columns+1)<=screen.width && side>=70,@"Clipped grid");
        check(CGSizeEqualToSize(DockFitSize(screen,screen),screen),@"Preview does not fill screen");
    }
    for (NSNumber *length in @[@320,@375,@414,@480,@568,@667,@736]) {
        NSUInteger stride = length.unsignedIntegerValue+20;
        check(DockNearestPage(-100,stride,40)==0,@"Left bounce went past first photo");
        check(DockNearestPage(39*stride+300,stride,40)==39,@"Right bounce went past last photo");
        check(DockNearestPage(stride/2-1,stride,40)==0 && DockNearestPage(stride/2+1,stride,40)==1,@"Paging threshold incorrect");
        for (NSUInteger i=0; i<40; ++i)
            check(DockNearestPage(i*stride,stride,40)==i,@"Rotation changed the photo");
        check(DockNearestPage(120,stride,1)==0,@"Single photo should stay put");
    }
}

static NSData *webp(int w, int h) {
    NSMutableData *pixels = [NSMutableData dataWithLength:w*h*3];
    uint8_t *bytes = NULL;
    size_t size = WebPEncodeRGB(pixels.bytes,w,h,3*w,80,&bytes);
    NSData *result = [NSData dataWithBytes:bytes length:size];
    WebPFree(bytes);
    return result;
}
static void checkDecode(void) {
    check(!DockCreatePreview(nil) && !DockCreatePreview([@"garbage" dataUsingEncoding:NSUTF8StringEncoding]),@"Invalid preview accepted");
    simulatedMB = 512;
    NSData *source = webp(1920,1080);
    CGImageRef wide = DockCreatePreview(source);
    check(wide && CGImageGetWidth(wide)==1440 && CGImageGetHeight(wide)==810,@"WebP preview exceeds memory budget or changed aspect ratio");
    NSMutableData *large = [NSMutableData data];
    CGImageDestinationRef dest = CGImageDestinationCreateWithData((__bridge CFMutableDataRef)large,CFSTR("public.jpeg"),1,NULL);
    CGImageDestinationAddImage(dest,wide,NULL);
    check(CGImageDestinationFinalize(dest),@"Large JPEG fixture failed");
    CFRelease(dest);
    CGImageRelease(wide);
    simulatedMB = 256;
    for (NSData *data in @[source,large]) {
        CGImageRef compact = DockCreatePreview(data);
        check(compact && CGImageGetWidth(compact)==960 && CGImageGetHeight(compact)==540,@"Budget on 256 MB devices");
        CGImageRelease(compact);
    }
    CGImageRef small = DockCreatePreview(webp(320,480));
    check(small && CGImageGetWidth(small)==320 && CGImageGetHeight(small)==480,@"Preview was needlessly upscaled");
    NSMutableData *jpeg = [NSMutableData data];
    CGImageDestinationRef writer = CGImageDestinationCreateWithData((__bridge CFMutableDataRef)jpeg,CFSTR("public.jpeg"),1,NULL);
    CGImageDestinationAddImage(writer,small,(__bridge CFDictionaryRef)@{(__bridge id)kCGImagePropertyOrientation:@6});
    check(CGImageDestinationFinalize(writer),@"JPEG fixture failed");
    CFRelease(writer);
    CGImageRelease(small);
    CGImageRef upright = DockCreatePreview(jpeg);
    check(upright && CGImageGetWidth(upright)==480 && CGImageGetHeight(upright)==320,@"JPEG orientation was lost");
    CGImageRelease(upright);
    check(!DockCreatePreview(webp(3000,2100)),@"Overlarge WebP was accepted");
}
static void checkCache(void) {
    DockPreviewCache *cache = [[DockPreviewCache alloc] initWithByteLimit:10];
    [cache setObject:@"first" forKey:@"a" cost:4];
    [cache setObject:@"second" forKey:@"b" cost:6];
    check([[cache objectForKey:@"a"] isEqual:@"first"],@"Miss at exact byte limit");
    [cache setObject:@"third" forKey:@"c" cost:5];
    check(![cache objectForKey:@"b"] && [cache objectForKey:@"a"],@"Recently viewed photo evicted");
    [cache setObject:@"new" forKey:@"a" cost:1];
    [cache setObject:@"fourth" forKey:@"d" cost:4];
    [cache setObject:@"too large" forKey:@"e" cost:11];
    check(![cache objectForKey:@"e"] && [cache objectForKey:@"c"] &&
          [[cache objectForKey:@"a"] isEqual:@"new"] && [cache objectForKey:@"d"],@"Incorrect replacement or oversized image");
    [cache setObject:@"large" forKey:@"x" cost:10];
    check(![cache objectForKey:@"a"] && ![cache objectForKey:@"d"] && [cache objectForKey:@"x"],@"Budget not enforced");
    DockPreviewCache *fresh = [[DockPreviewCache alloc] initWithByteLimit:10];
    check(![fresh objectForKey:@"x"],@"Preview crossed viewer sessions");
    puts("Viewer cache byte limit, recency, replacement, oversize and session isolation passed.");
}

static NSData *readPreview(DockPreviewCache *cache, NSString *key) {
    __block BOOL done = NO;
    __block NSData *value = nil;
    [cache readDataForKey:key reply:^(NSData *data) {
        check(NSThread.isMainThread,@"Preview callback left the UI thread");
        value = data;
        done = YES;
    }];
    NSDate *timeout = [NSDate dateWithTimeIntervalSinceNow:10];
    while (!done && timeout.timeIntervalSinceNow>0)
        CFRunLoopRunInMode(kCFRunLoopDefaultMode,0.003,false);
    check(done,@"Preview I/O timed out");
    return value;
}
static void checkSpill(void) {
    simulatedMB = 512;
    DockPreviewCache *cache = [DockPreviewCache compressedCache];
    NSUInteger ram = [[cache valueForKey:@"limit"] unsignedIntegerValue];
    NSUInteger disk = [[cache valueForKey:@"diskLimit"] unsignedIntegerValue];
    check(DockDecodedPreviewBytes()+ram+disk==150000000,@"Combined viewer budget");
    NSData *sample = [NSMutableData dataWithLength:1000000];
    for (int i=0;i<8;i++) [cache setObject:sample forKey:@(i).stringValue cost:sample.length];
    check(![cache valueForKey:@"storage"],@"A short session created files");
    [cache setObject:sample forKey:@"8" cost:sample.length];
    check(![cache objectForKey:@"0"] && [readPreview(cache,@"0") isEqual:sample],@"First spill lost data");
    TileStorage *storage = [cache valueForKey:@"storage"];
    NSString *path = [storage valueForKey:@"directory"];
    check([path.lastPathComponent hasPrefix:@"ferry-previews-"],@"Preview data outside temporary folder");

    // Read an older file just before the disk budget fills. It should outlive
    // less recently used files, even when there are more than 128 photos.
    for (int i=9;i<136;i++) {
        [cache setObject:sample forKey:@(i).stringValue cost:sample.length];
        if (i==105) check([readPreview(cache,@"0") isEqual:sample],@"Premature eviction");
        if (i%8==7) {
            check(!readPreview(cache,@"missing"),@"Unexpected cache hit");
            check(storage.usedBytes<=disk,@"Temporary preview disk limit exceeded");
        }
    }
    check(!readPreview(cache,@"1") && [readPreview(cache,@"0") isEqual:sample],@"Disk eviction ignored recency");
    check(storage.usedBytes>disk-2000000,@"Disk cache underfilled");
    unsigned long long measured = 0;
    NSFileManager *fm = NSFileManager.defaultManager;
    for (NSString *name in [fm contentsOfDirectoryAtPath:path error:NULL]) {
        struct stat info;
        check(!lstat([path stringByAppendingPathComponent:name].fileSystemRepresentation,&info),@"Missing temporary file");
        measured += MAX(info.st_size,info.st_blocks*512LL);
    }
    check(measured==storage.usedBytes && measured+ram+DockDecodedPreviewBytes()<=150000000,@"Actual cache allocation exceeded 150 MB");

    // Closing while a write is pending must purge just that viewer's files.
    [cache setObject:sample forKey:@"last" cost:sample.length];
    [cache discard];
    [cache setObject:sample forKey:@"late" cost:sample.length];
    check(!readPreview(cache,@"late"),@"A late callback repopulated a closed session");
    simulatedMB = 256;
    DockPreviewCache *other = [DockPreviewCache compressedCache];
    check(!readPreview(other,@"0"),@"Another viewer inherited private previews");
    check(DockDecodedPreviewBytes()+[[other valueForKey:@"limit"] unsignedIntegerValue]+
          [[other valueForKey:@"diskLimit"] unsignedIntegerValue]==150000000,@"Compact viewer budget");
    NSData *large = [NSMutableData dataWithLength:3*1024*1024];
    [other setObject:large forKey:@"large" cost:large.length];
    check([readPreview(other,@"large") isEqual:large],@"Large compressed response was dropped");
    check(![fm fileExistsAtPath:path],@"Closed preview directory survived cleanup");
    [other discard];
    simulatedMB = 0;
    puts("150 MB viewer budget, RAM overflow, actual file sizes, recency, isolation and cleanup passed.");
}

int main(void) {
    @autoreleasepool {
        checkCache();
        checkSpill();
        checkGeometry();
        checkDecode();
        puts("Four iPhone layouts, paging, zoom, orientation and 256/512 MB WebP and JPEG budgets passed.");
    }
}
