#import "FerryAPI.h"
#import "Server.h"

@interface FerryTransfer ()
@property(nonatomic, strong) NSURLConnection *connection;
@property(nonatomic, strong) NSMutableData *data;
@property(nonatomic, copy) NSString *file;
@property(nonatomic, copy) FerryReply reply;
@property(nonatomic) NSInteger status;
@property(nonatomic) NSUInteger limit;
@end

@implementation FerryTransfer
- (void)cancel {
    [_connection cancel];
    _connection = nil;
    _reply = nil;
    _data = nil;
}
- (void)finish:(NSString *)problem {
    FerryReply reply = _reply;
    NSData *data = _data;
    [self cancel];
    if (reply) reply(problem ? nil : data, problem);
}
- (void)start:(NSURLRequest *)request {
    _data = [NSMutableData data];
    _connection = [[NSURLConnection alloc] initWithRequest:request delegate:self startImmediately:NO];
    if (!_connection) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self finish:@"Cannot make this request."]; });
        return;
    }
    [_connection scheduleInRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];
    [_connection start];
}
- (NSURLRequest *)connection:(NSURLConnection *)c willSendRequest:(NSURLRequest *)request
            redirectResponse:(NSURLResponse *)redirect {
    if (!redirect) return request;
    [self finish:@"Redirect refused. Check the server address."];
    return nil;
}
- (NSInputStream *)connection:(NSURLConnection *)c needNewBodyStream:(NSURLRequest *)r {
    return _file ? [NSInputStream inputStreamWithFileAtPath:_file] : nil;
}
- (void)connection:(NSURLConnection *)c didReceiveResponse:(NSURLResponse *)r {
    _status = [(NSHTTPURLResponse *)r statusCode];
    if ([r expectedContentLength] > (long long)_limit) [self finish:@"Response too large."];
}
- (void)connection:(NSURLConnection *)c didReceiveData:(NSData *)d {
    if (d.length > _limit - _data.length) [self finish:@"Response too large."];
    else [_data appendData:d];
}
- (void)connection:(NSURLConnection *)c didFailWithError:(NSError *)error {
    [self finish:(error.code == NSURLErrorTimedOut ? @"Timed out. Try again." : @"Check home Wi-Fi and server.")];
}
- (void)connectionDidFinishLoading:(NSURLConnection *)c {
    NSString *problem = nil;
    if (_status == 401) problem = @"Check your Immich API key.";
    else if (_status == 403) problem = @"Check API key permissions.";
    else if (_status == 413) problem = @"Photo too large for server.";
    else if (_status == 507) problem = @"Server storage is full.";
    else if (_status < 200 || _status >= 300)
        problem = [NSString stringWithFormat:@"Immich returned HTTP %ld.", (long)_status];
    [self finish:problem];
}
@end

@implementation FerryAPI
- (instancetype)initWithRoot:(NSString *)root key:(NSString *)key {
    if ((self = [super init])) {
        _root = [root copy];
        _key = [key copy];
    }
    return self;
}
- (FerryTransfer *)request:(NSString *)path body:(NSDictionary *)json file:(NSString *)file
                 boundary:(NSString *)boundary reply:(FerryReply)reply {
    if ((json || file) && _allowed && !_allowed()) {
        FerryTransfer *blocked = [FerryTransfer new];
        blocked.reply = reply;
        dispatch_async(dispatch_get_main_queue(), ^{ [blocked finish:@"Waiting for home Wi-Fi."]; });
        return blocked;
    }
    NSMutableURLRequest *r = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:[_root stringByAppendingString:path]]
        cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:file ? 120 : 25];
    [r setAllowsCellularAccess:NO];
    [r setHTTPShouldHandleCookies:NO];
    [r setValue:@"no-store" forHTTPHeaderField:@"Cache-Control"];
    [r setValue:_key forHTTPHeaderField:@"x-api-key"];
    if (json || file) [r setHTTPMethod:@"POST"];
    if (json) {
        [r setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
        [r setHTTPBody:[NSJSONSerialization dataWithJSONObject:json options:0 error:NULL]];
    }
    if (file) {
        NSDictionary *attrs = [[NSFileManager defaultManager] attributesOfItemAtPath:file error:NULL];
        [r setValue:[NSString stringWithFormat:@"multipart/form-data; boundary=%@", boundary] forHTTPHeaderField:@"Content-Type"];
        [r setValue:[attrs[NSFileSize] stringValue] forHTTPHeaderField:@"Content-Length"];
        [r setHTTPBodyStream:[NSInputStream inputStreamWithFileAtPath:file]];
    }
    FerryTransfer *t = [FerryTransfer new];
    t.file = file;
    t.limit = (json || file) ? 1024*1024 : 8*1024*1024;
    t.reply = reply;
    if (!json && !file && _allowed) {
        // CaptiveNetwork can block on IPC. Keep per-image Wi-Fi checks out of
        // collection view layout, and honor cancellation while checking.
        BOOL (^check)(void) = _allowed;
        dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT,0), ^{
            BOOL allowed = check();
            dispatch_async(dispatch_get_main_queue(), ^{
                if (!t.reply) return;
                if (allowed) [t start:r];
                else [t finish:@"Waiting for home Wi-Fi."];
            });
        });
    } else [t start:r];
    return t;
}
- (FerryTransfer *)page:(id)token reply:(FerryReply)reply {
    NSMutableDictionary *query = [@{@"type":@"IMAGE", @"size":@40, @"order":@"desc", @"withExif":@YES} mutableCopy];
    if ([token isKindOfClass:[NSString class]]) query[@"cursor"] = token;
    else query[@"page"] = token ?: @1;
    return [self request:@"/search/metadata" body:query file:nil boundary:nil reply:^(NSData *d, NSString *problem) {
        if (problem) { reply(nil, problem); return; }
        id json = [NSJSONSerialization JSONObjectWithData:d options:0 error:NULL];
        id assets = [json isKindOfClass:[NSDictionary class]] ? json[@"assets"] : nil;
        if (![assets isKindOfClass:[NSDictionary class]] || ![assets[@"items"] isKindOfClass:[NSArray class]]) {
            reply(nil, @"Invalid Immich gallery response."); return;
        }
        NSMutableArray *ids = [NSMutableArray array];
        NSMutableDictionary *versions = [NSMutableDictionary dictionary];
        NSMutableDictionary *details = [NSMutableDictionary dictionary];
        for (id item in assets[@"items"]) {
            NSString *uid = [item isKindOfClass:[NSDictionary class]] ? item[@"id"] : nil;
            if (![uid isKindOfClass:[NSString class]] || ![[NSUUID alloc] initWithUUIDString:uid] || versions[uid]) continue;
            [ids addObject:uid];
            details[uid] = DockMetadata(item);
            NSString *date = [item[@"updatedAt"] isKindOfClass:[NSString class]] ? item[@"updatedAt"] : @"";
            NSString *hash = [item[@"thumbhash"] isKindOfClass:[NSString class]] ? item[@"thumbhash"] : @"";
            versions[uid] = (date.length || hash.length) ? [NSString stringWithFormat:@"%@|%@",date,hash] : @"";
        }
        id next = assets[@"nextCursor"];
        if (![next isKindOfClass:[NSString class]] || ![next length]) {
            id page = assets[@"nextPage"];
            next = ([page respondsToSelector:@selector(integerValue)] && [page integerValue]>0) ?
                @([page integerValue]) : nil;
        }
        reply(@{@"ids":ids, @"versions":versions, @"details":details, @"next":next ?: [NSNull null]}, nil);
    }];
}
- (FerryTransfer *)photo:(NSString *)identifier preview:(BOOL)large reply:(FerryReply)reply {
    NSString *path = [NSString stringWithFormat:@"/assets/%@/thumbnail?size=%@", identifier, large ? @"preview" : @"thumbnail"];
    return [self request:path body:nil file:nil boundary:nil reply:reply];
}
- (FerryTransfer *)upload:(NSString *)path boundary:(NSString *)boundary reply:(FerryReply)reply {
    return [self request:@"/assets" body:nil file:path boundary:boundary reply:^(NSData *d, NSString *problem){
        if (problem) { reply(nil, problem); return; }
        id result = [NSJSONSerialization JSONObjectWithData:d options:0 error:NULL];
        if ([result isKindOfClass:[NSDictionary class]] && [result[@"id"] isKindOfClass:[NSString class]]
            && [result[@"id"] length] && ( [result[@"status"] isEqual:@"created"] || [result[@"status"] isEqual:@"duplicate"])) {
            reply(@{@"id":result[@"id"],@"status":result[@"status"]},nil);
        } else reply(nil, @"No upload confirmation.");
    }];
}
@end

static BOOL putString(FILE *stream, NSString *s) {
    NSData *d = [s dataUsingEncoding:NSUTF8StringEncoding];
    return fwrite(d.bytes, 1, d.length, stream) == d.length;
}
BOOL FerryWritePhoto(NSString *path, NSString *boundary, NSString *name, NSDate *date,
                     long long length, PhotoReader reader) {
    if (!date || !name.length || length <= 0) return NO;
    FILE *stream = fopen([path fileSystemRepresentation], "wb");
    if (!stream) return NO;
    NSDateFormatter *fmt = [NSDateFormatter new];
    fmt.locale = [[NSLocale alloc] initWithLocaleIdentifier:@"en_US_POSIX"];
    fmt.timeZone = [NSTimeZone timeZoneForSecondsFromGMT:0];
    fmt.dateFormat = @"yyyy-MM-dd'T'HH:mm:ss.SSS'Z'";
    NSString *stamp = [fmt stringFromDate:date];
    NSCharacterSet *unsafe = [NSCharacterSet characterSetWithCharactersInString:@"\"\r\n/\\"];
    NSString *clean = [[name componentsSeparatedByCharactersInSet:unsafe] componentsJoinedByString:@"_"];
    NSString *ext = [[clean pathExtension] lowercaseString];
    NSString *mime = (@{@"jpg":@"image/jpeg", @"jpeg":@"image/jpeg", @"png":@"image/png", @"gif":@"image/gif"})[ext] ?: @"application/octet-stream";
    BOOL ok = YES;
    for (NSString *field in @[@"fileCreatedAt",@"fileModifiedAt"]) {
        ok = ok && putString(stream,[NSString stringWithFormat:@"--%@\r\nContent-Disposition: form-data; name=\"%@\"\r\n\r\n%@\r\n",boundary,field,stamp]);
    }
    ok = ok && putString(stream,[NSString stringWithFormat:@"--%@\r\nContent-Disposition: form-data; name=\"assetData\"; filename=\"%@\"\r\nContent-Type: %@\r\n\r\n",boundary,clean,mime]);
    uint8_t buffer[32768];
    for (long long offset=0; ok && offset<length;) {
        @autoreleasepool {
            NSUInteger wanted = (NSUInteger)MIN((long long)sizeof(buffer), length-offset);
            NSUInteger n = reader(buffer,offset,wanted);
            ok = n > 0 && n <= wanted && fwrite(buffer,1,n,stream) == n;
            if (ok) offset += n;
        }
    }
    ok = ok && putString(stream,[NSString stringWithFormat:@"\r\n--%@--\r\n",boundary]);
    if (fclose(stream)) ok = NO;
    if (!ok) [[NSFileManager defaultManager] removeItemAtPath:path error:NULL];
    return ok;
}
