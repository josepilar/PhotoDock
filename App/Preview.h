#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>

// Downsample previews for the device. Uploaded originals are unaffected.
CGImageRef DockCreatePreview(NSData *data) CF_RETURNS_RETAINED;
CGSize DockFitSize(CGSize image, CGSize screen);
CGRect DockZoomRect(CGSize photo, CGSize screen, CGPoint point);
NSUInteger DockNearestPage(CGFloat offset, CGFloat stride, NSUInteger count);
