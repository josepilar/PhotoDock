#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>

// Downsample previews for the device. Uploaded originals are unaffected.
CGImageRef DockCreatePreview(NSData *data) CF_RETURNS_RETAINED;
CGSize DockFitSize(CGSize image, CGSize screen);
CGRect DockZoomRect(CGSize photo, CGSize screen, CGPoint point);
NSUInteger DockNearestPage(CGFloat offset, CGFloat stride, NSUInteger count);

// Main-thread interface. Decoded images stay in RAM. Only compressed server
// previews can overflow to temporary storage during this viewer session.
enum { DockViewerCacheBytes = 150000000 };
NSUInteger DockDecodedPreviewBytes(void);
@interface DockPreviewCache : NSObject
- (instancetype)initWithByteLimit:(NSUInteger)limit;
+ (instancetype)compressedCache;
- (void)readDataForKey:(NSString *)key reply:(void (^)(NSData *data))reply;
- (void)discard;
- (id)objectForKey:(NSString *)key;
- (void)setObject:(id)object forKey:(NSString *)key cost:(NSUInteger)cost;
@end
