#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>

// Downsample previews for the device. Uploaded originals are unaffected.
CGImageRef DockCreatePreview(NSData *data) CF_RETURNS_RETAINED;
CGSize DockFitSize(CGSize image, CGSize screen);
CGRect DockZoomRect(CGSize photo, CGSize screen, CGPoint point);
NSUInteger DockNearestPage(CGFloat offset, CGFloat stride, NSUInteger count);

// Main-thread only. Each viewer owns separate budgets for images and wire data.
@interface DockPreviewCache : NSObject
- (instancetype)initWithByteLimit:(NSUInteger)limit;
- (id)objectForKey:(NSString *)key;
- (void)setObject:(id)object forKey:(NSString *)key cost:(NSUInteger)cost;
@end
