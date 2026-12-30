#import "LocalPhotos.h"
#import "Device.h"
#import "Preview.h"
#import "Server.h"
#import <AssetsLibrary/AssetsLibrary.h>

@implementation LocalPhotos {
    ALAssetsLibrary *_library;
    NSDictionary *_catalog;
    dispatch_queue_t _reading;
}
- (instancetype)init {
    if ((self=[super init])) {
        _library = [ALAssetsLibrary new];
        _reading = dispatch_queue_create("local.photoferry.originals",DISPATCH_QUEUE_SERIAL);
    }
    return self;
}
- (void)indexEntries:(NSArray *)entries {
    // Reuse the Camera Roll scan. No original is read until the viewer asks.
    NSMutableDictionary *catalog = [NSMutableDictionary dictionary];
    for (NSDictionary *entry in entries) {
        for (id key in @[entry[@"size"],entry[@"name"]]) {
            if (!catalog[key]) catalog[key] = [NSMutableArray array];
            [catalog[key] addObject:entry];
        }
    }
    _catalog = catalog;
}
- (void)load:(NSDictionary *)metadata reply:(void (^)(UIImage *))reply {
    NSString *checksum = metadata[@"checksum"];
    id key = metadata[@"fileSizeInByte"] ?: metadata[@"originalFileName"];
    NSArray *matches = key ? _catalog[key] : nil;
    if (!matches.count || [metadata[@"isEdited"] boolValue] || checksum.length!=28 ||
        [ALAssetsLibrary authorizationStatus]!=ALAuthorizationStatusAuthorized) { reply(nil); return; }
    [self tryEntries:matches index:0 checksum:checksum reply:reply];
}
- (void)tryEntries:(NSArray *)entries index:(NSUInteger)i checksum:(NSString *)checksum reply:(void (^)(UIImage *))reply {
    if (i>=entries.count) { reply(nil); return; }
    NSDictionary *entry = entries[i];
    void (^finish)(UIImage *) = ^(UIImage *image) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (image) reply(image);
            else [self tryEntries:entries index:i+1 checksum:checksum reply:reply];
        });
    };
    [_library assetForURL:entry[@"url"] resultBlock:^(ALAsset *asset) {
        dispatch_async(self->_reading, ^{
            @autoreleasepool {
                ALAssetRepresentation *rep = asset.defaultRepresentation;
                if (!rep || rep.size!=[entry[@"size"] longLongValue] ||
                    ![[asset valueForProperty:ALAssetPropertyDate] isEqual:entry[@"date"]]) { finish(nil); return; }
                // For larger files on a 256 MB phone, hash in chunks and use the
                // system screen image instead of buffering the whole file.
                long long budget = (DockLowMemory() ? 2 : 6) * 1024 * 1024;
                NSMutableData *data = rep.size<=budget ? [NSMutableData dataWithLength:(NSUInteger)rep.size] : nil;
                BOOL matched = DockMatchesChecksum(checksum,rep.size,^NSUInteger(uint8_t *buffer,long long offset,NSUInteger n) {
                    NSUInteger got = [rep getBytes:buffer fromOffset:offset length:n error:NULL];
                    if (data && got<=n) memcpy((uint8_t *)data.mutableBytes+offset,buffer,got);
                    return got;
                });
                if (!matched) { finish(nil); return; }
                // Downsample the original. AssetsLibrary can supply an upright,
                // screen-sized image when the file exceeds the decode budget.
                CGImageRef cg = data ? DockCreatePreview(data) : NULL;
                UIImage *image = cg ? [UIImage imageWithCGImage:cg] : nil;
                if (cg) CGImageRelease(cg);
                if (!image) {
                    CGImageRef screen = rep.fullScreenImage;
                    if (screen) image = [UIImage imageWithCGImage:screen];
                }
                finish(image);
            }
        });
    } failureBlock:^(NSError *error) { finish(nil); }];
}
@end
