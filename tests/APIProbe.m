#import "FerryAPI.h"
#import "Server.h"

static void check(BOOL ok, NSString *msg) {
    if (!ok) { fprintf(stderr, "%s\n", msg.UTF8String); exit(1); }
}
static id waitFor(FerryTransfer *(^start)(FerryReply), BOOL expectFailure) {
    __block id result = nil;
    __block BOOL done = NO;
    FerryTransfer *task = start(^(id value, NSString *problem) {
        check(expectFailure ? problem!=nil : problem==nil, problem ?: @"Expected request to fail");
        result = value;
        done = YES;
    });
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:30];
    while (!done && [deadline timeIntervalSinceNow]>0)
        [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
    [task cancel];
    check(done,@"Request timeout");
    return result;
}
int main(int argc, char **argv) {
    @autoreleasepool {
        check(argc==1 || argc==3,@"Usage: APIProbe [SERVER_URL KEY_FILE]");
        BOOL live = argc==3;
        NSString *root = live ? DockServerRoot(@(argv[1])) : @"http://127.0.0.1:39872/api";
        check(root.length>0,@"Invalid server address");
        NSString *key = live ? [[NSString stringWithContentsOfFile:@(argv[2]) encoding:NSUTF8StringEncoding error:NULL]
            stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] : @"test";
        check(key.length>0,@"Missing key");
        FerryAPI *api = [[FerryAPI alloc] initWithRoot:root key:key];
        NSDictionary *page = waitFor(^FerryTransfer *(FerryReply r) { return [api page:nil reply:r]; },NO);
        NSString *item = [page[@"ids"] firstObject];
        check(item!=nil,@"Expected a photo");
        if (!live) {
            check([page[@"versions"][item] isEqual:@"2012-09-19T12:00:00Z|example"],@"Missing thumbnail revision");
            check([page[@"details"][item][@"model"] isEqual:@"iPhone 4"] && [page[@"details"][item][@"fileSizeInByte"] isEqual:@12345],@"Missing photo details");
            api.allowed = ^BOOL{ return NO; };
            waitFor(^FerryTransfer *(FerryReply r){return [api photo:item preview:NO reply:r];}, YES);
            api.allowed = ^BOOL{ return YES; };
            FerryTransfer *cancelled = [api photo:item preview:NO reply:^(id value,NSString *error) {
                check(NO,@"Cancelled thumbnail still completed");
            }];
            [cancelled cancel];
        }
        if (page[@"next"] != [NSNull null]) {
            NSDictionary *more = waitFor(^FerryTransfer *(FerryReply r) {return [api page:page[@"next"] reply:r];}, NO);
            check([more[@"ids"] count] && ![item isEqual:[more[@"ids"] firstObject]], @"Pagination failed");
        }
        for (NSNumber *large in @[@NO,@YES]) {
            NSData *data = waitFor(^FerryTransfer *(FerryReply r){return [api photo:item preview:large.boolValue reply:r];},NO);
            check(data.length>0,@"Empty photo");
        }
        puts("Gallery, pagination and images passed.");
        if (live) return 0;  // Never upload to a real library in the probe.
        NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
        NSString *boundary = NSUUID.UUID.UUIDString;
        NSDate *date = [NSDate dateWithTimeIntervalSince1970:1609459200];
        check(!FerryWritePhoto(path,boundary,@"A.JPG",date,100, ^NSUInteger(uint8_t *buf,long long off,NSUInteger n){ return 0; }),@"Failed read accepted");
        check(![[NSFileManager defaultManager] fileExistsAtPath:path], @"Left partial file");
        check(FerryWritePhoto(path,boundary,@"IMG_0001.JPG",date,180000, ^NSUInteger(uint8_t *buf,long long off,NSUInteger n){
            n = MIN(n, 7743);
            for(NSUInteger i=0;i<n;i++) buf[i]=(off+i)%251;
            return n;
        }),@"Multipart staging failed");
        for (NSString *want in @[@"created",@"duplicate",@"invalid",@"failed",@"redirect"]) {
            BOOL fail = ![want isEqual:@"created"] && ![want isEqual:@"duplicate"];
            id result = waitFor(^FerryTransfer *(FerryReply r){return [api upload:path boundary:boundary reply:r];},fail);
            if (!fail) check([result[@"status"] isEqual:want] && [result[@"id"] isEqual:item],@"Wrong upload ID or status");
        }
        [[NSFileManager defaultManager] removeItemAtPath:path error:NULL];
        puts("Byte-exact upload, duplicate, failed read, invalid ACK, HTTP error and redirect passed.");
    }
    return 0;
}
