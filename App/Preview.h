#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>

// A full preview and two neighbors may be resident on the iPhone 4.
CGImageRef DockCreatePreview(NSData *data) CF_RETURNS_RETAINED;
CGSize DockFitSize(CGSize image, CGSize screen);
CGRect DockZoomRect(CGSize photo, CGSize screen, CGPoint point);
NSUInteger DockNearestPage(CGFloat offset, CGFloat stride, NSUInteger count);
