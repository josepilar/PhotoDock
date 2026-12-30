#import <UIKit/UIKit.h>
#import "FerryAPI.h"
@class LocalPhotos;

@interface Backup : NSObject
@property(nonatomic, copy) void (^changed)(NSString *status, float progress);
@property(nonatomic, copy) void (^uploaded)(void);
@property(nonatomic, copy) void (^createdPhoto)(NSString *identifier, NSData *pixels);
@property(nonatomic, readonly) BOOL busy;
@property(nonatomic, readonly) NSDictionary *history;
@property(nonatomic, readonly) LocalPhotos *local;
- (void)indexIfAllowed;
- (instancetype)initWithAPI:(FerryAPI *)api ledger:(NSString *)path;
- (void)scan;
- (void)stop;
@end
