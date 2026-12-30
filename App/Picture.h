#import <UIKit/UIKit.h>
#import "FerryAPI.h"
@class LocalPhotos;
@class Thumbnails;

@interface Picture : UIViewController
@property(nonatomic, strong) LocalPhotos *local;
@property(nonatomic, copy) NSDictionary *details;
@property(nonatomic) BOOL offline;
@property(nonatomic, weak) Thumbnails *offlineTiles;
@property(nonatomic, copy) UIImage *(^thumbnail)(NSString *identifier);
@property(nonatomic, copy) void (^returnToPhoto)(NSString *identifier);
- (instancetype)initWithAPI:(FerryAPI *)api items:(NSArray *)items index:(NSUInteger)index;
@end
