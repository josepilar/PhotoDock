#import <UIKit/UIKit.h>
#import "FerryAPI.h"

@interface Photos : UIViewController
@property(nonatomic, copy) void (^settings)(void);
- (void)connect:(FerryAPI *)api automatic:(BOOL)automatic ledger:(NSString *)ledger;
- (void)setDiskLimitMB:(NSUInteger)megabytes;
- (void)diskUsage:(void (^)(unsigned long long bytes))reply;
- (void)clearCache:(void (^)(void))completion;
- (void)setAutoUpload:(BOOL)enabled;
- (NSDictionary *)backupHistory;
- (void)disconnect;
- (void)resume;
@end
