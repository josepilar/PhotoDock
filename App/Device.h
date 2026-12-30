#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>

// The standalone probes supply their own RAM size at link time.
unsigned long long DockPhysicalMemory(void);

// Leave headroom for the OS on 256 MB devices such as the 3GS and iPod touch 4.
// Reported physical memory can be a little below the nominal RAM size.
static inline BOOL DockLowMemory(void) {
    return DockPhysicalMemory() < 384ULL * 1024 * 1024;
}

// Four 75 pt cells at 320 pt. Add a fifth column on the wider iPhones.
// Flow layout distributes the fractional remainder in the gaps.
static inline NSUInteger DockColumns(CGFloat width) { return width >= 375 ? 5 : 4; }
static inline CGFloat DockTileSide(CGFloat width) {
    return MAX(1, floor((width - 4) / DockColumns(width)) - 4);
}
static inline CGFloat DockInsertedHeight(NSUInteger count, CGFloat width) {
    return round((double)count / DockColumns(width)) * (DockTileSide(width) + 4);
}
