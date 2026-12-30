#import <Foundation/Foundation.h>

enum { DockDefaultCacheMB = 100, DockMaximumCacheMB = 500, DockBytesPerMB = 1000000 };
extern NSString *const DockCacheLimitKey;
NSUInteger DockCacheLimitMB(NSUserDefaults *prefs);

// Confined to the serial thumbnail worker. The directory holds only disposable
// tiles, never the account credential, backup ledger or staged upload.
@interface TileStorage : NSObject
@property(nonatomic, readonly) unsigned long long usedBytes;
- (instancetype)initWithDirectory:(NSString *)directory;
- (void)resizeToMB:(NSUInteger)megabytes;
- (NSData *)read:(NSString *)key;
- (BOOL)contains:(NSString *)key;
- (void)write:(NSData *)pixels forKey:(NSString *)key;
@end
