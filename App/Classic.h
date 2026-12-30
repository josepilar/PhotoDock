#import <UIKit/UIKit.h>

// UIKit on iOS 6 already supplies these materials. On later versions use
// the launch screen palette for our own bars and grouped tables only.
static inline UIImage *DockBarImage(void) {
    if ([UIDevice.currentDevice.systemVersion integerValue]<7) return nil;
    return [[UIImage imageNamed:@"DockBar"] resizableImageWithCapInsets:UIEdgeInsetsZero];
}

static inline void DockStyleTable(UITableView *table) {
    if ([UIDevice.currentDevice.systemVersion integerValue]<7) return;
    UIImage *stripes = [UIImage imageNamed:@"DockStripes"];
    if (!stripes) return;
    table.backgroundView = nil;
    table.backgroundColor = [UIColor colorWithPatternImage:stripes];
}
