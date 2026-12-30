#import <Foundation/Foundation.h>

// A snapshot keeps the viewer stable while the grid receives new photos.
@interface Gallery : NSObject
@property(nonatomic, readonly, copy) NSArray *ids;
@property(nonatomic, readonly, copy) NSDictionary *versions, *details;
@property(nonatomic, readonly, strong) id next;
- (Gallery *)merging:(NSDictionary *)page append:(BOOL)append preserveTail:(BOOL)keep;
- (NSDictionary *)changesFrom:(Gallery *)old;
- (Gallery *)keepingCachedTail:(Gallery *)cached;
- (NSData *)archiveIncluding:(BOOL (^)(NSString *uid,NSString *revision))include;
+ (Gallery *)restore:(NSData *)archive available:(BOOL (^)(NSString *uid,NSString *revision))available;
@end
