#import "FerryAPI.h"
#import <CoreGraphics/CoreGraphics.h>
@class Gallery;

// A collection cell is 75 points on the Retina display. Pixels are premultiplied BGRA.
enum { DockSide = 150, DockBytes = DockSide * DockSide * 4 };
NSData *DockThumbnailPixels(NSData *encoded);
NSData *DockTileFromImage(CGImageRef image);
CGImageRef DockCreateThumbnail(NSData *pixels) CF_RETURNS_RETAINED;

@interface Thumbnails : NSObject
@property(nonatomic, copy) void (^loaded)(NSString *identifier, NSData *pixels);
- (instancetype)initWithAPI:(FerryAPI *)api directory:(NSString *)directory;
- (void)setDiskLimitMB:(NSUInteger)megabytes;
- (void)diskUsage:(void (^)(unsigned long long bytes))reply;
- (void)restoreGallery:(void (^)(Gallery *gallery))reply;
- (void)storeGallery:(Gallery *)gallery;
- (void)clearDisk:(void (^)(void))completion;
- (void)setOffline:(BOOL)offline;
- (void)updateVersions:(NSDictionary *)versions replacing:(BOOL)replace;
- (void)rememberUpload:(NSString *)identifier pixels:(NSData *)pixels;
- (NSData *)cached:(NSString *)identifier;
- (void)readTile:(NSString *)identifier reply:(void (^)(NSData *pixels))reply;
- (void)show:(NSArray *)visible ahead:(NSArray *)ahead;
- (void)releaseMemory;
- (void)stopClearingDisk:(BOOL)clear;
@end
