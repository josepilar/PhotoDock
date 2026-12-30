#import <Foundation/Foundation.h>

typedef void (^FerryReply)(id value, NSString *problem);
typedef NSUInteger (^PhotoReader)(uint8_t *buffer, long long offset, NSUInteger count);

@interface FerryTransfer : NSObject <NSURLConnectionDataDelegate>
@property(nonatomic, readonly) NSInteger status;
- (void)cancel;
@end

@interface FerryAPI : NSObject
@property(nonatomic, copy, readonly) NSString *root;
@property(nonatomic, copy) BOOL (^allowed)(void);
@property(nonatomic, copy, readonly) NSString *key;
- (instancetype)initWithRoot:(NSString *)root key:(NSString *)key;
- (FerryTransfer *)page:(id)token reply:(FerryReply)reply;
- (FerryTransfer *)photo:(NSString *)identifier preview:(BOOL)large reply:(FerryReply)reply;
- (FerryTransfer *)upload:(NSString *)path boundary:(NSString *)boundary reply:(FerryReply)reply;
@end

// Stage an original in bounded chunks, on a worker queue. No JPEG re-encoding.
BOOL FerryWritePhoto(NSString *path, NSString *boundary, NSString *name, NSDate *date,
                     long long length, PhotoReader reader);
