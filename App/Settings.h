#import "Photos.h"
typedef void (^ConnectionChange)(FerryAPI *api,BOOL automatic);

@interface Settings : UITableViewController
@property(nonatomic, weak) Photos *photos;
@property(nonatomic, copy) ConnectionChange apply;
@end

@interface Connection : UITableViewController
@property(nonatomic) BOOL connected;
@property(nonatomic, copy) ConnectionChange apply;
@end
