#import <Foundation/Foundation.h>

enum { DockDefaultCacheMB = 100, DockMaximumCacheMB = 500, DockBytesPerMB = 1000000 };
extern NSString *const DockCacheLimitKey;
NSUInteger DockCacheLimitMB(NSUserDefaults *prefs);

// Each store has its own disposable directory and runs on one serial queue.
// Thumbnail and full-screen sessions must never share a directory.
@interface TileStorage : NSObject
@property(nonatomic, readonly) unsigned long long usedBytes;
- (instancetype)initWithDirectory:(NSString *)directory;
- (void)resizeToMB:(NSUInteger)megabytes;
- (void)resizeToBytes:(NSUInteger)bytes;
- (NSData *)read:(NSString *)key;
- (BOOL)contains:(NSString *)key;
- (void)write:(NSData *)pixels forKey:(NSString *)key;
@end
