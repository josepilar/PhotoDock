#import <UIKit/UIKit.h>

@interface LocalPhotos : NSObject
- (void)indexEntries:(NSArray *)entries;
- (void)load:(NSDictionary *)metadata reply:(void (^)(UIImage *image))reply;
@end
