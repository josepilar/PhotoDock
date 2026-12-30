#import <UIKit/UIKit.h>
@interface Details : UITableViewController
+ (Details *)photo:(NSDictionary *)metadata;
+ (Details *)history:(NSDictionary *)history;
@end
