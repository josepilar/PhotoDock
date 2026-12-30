#import "Server.h"
#import "Gallery.h"

static void check(BOOL ok,NSString *problem) {
    if (!ok) { fprintf(stderr,"%s\n",problem.UTF8String); exit(1); }
}
static NSDictionary *page(NSArray *ids, id next) {
    NSMutableDictionary *v = [NSMutableDictionary dictionary], *m = [NSMutableDictionary dictionary];
    for (NSString *uid in ids) { v[uid] = @"v1"; m[uid] = @{@"width":@1024}; }
    return @{@"ids":ids,@"versions":v,@"details":m,@"next":next ?: NSNull.null};
}
int main(void) {
    @autoreleasepool {
        check([DockServerRoot(@" http://photos.example.com:2283/ ") isEqual:@"http://photos.example.com:2283/api"],@"Normalize an explicit port");
        check([DockServerRoot(@"HTTPS://Home.Example/immich/api/") isEqual:@"https://home.example/immich/api"],@"host normalization");
        check([DockServerRoot(@"http://[::1]:2283") isEqual:@"http://[::1]:2283/api"],@"IPv6");
        for (NSString *bad in @[@"",@"host",@"ftp://host",@"http://",@"http://u:p@host",@"https://host?apiKey=x",
                               @"https://host/abc#def",@"http://bad host",@"http://host:0",@"http://host:70000",
                               @"http://host:abc",@"http://host\\@other"]) check(!DockServerRoot(bad),bad);
        NSDictionary *meta = DockMetadata(@{@"checksum":@"abc",@"originalFileName":@"img.jpg",@"originalPath":@"/secret",
             @"exifInfo":@{@"fileSizeInByte":@150000,@"iso":@125,@"make":@"Apple",@"model":@"iPhone 4",
                            @"latitude":@44,@"longitude":@16,@"exposureTime":@"1/80",@"fNumber":@2.8,@"lensModel":NSNull.null}});
        check([meta[@"fileSizeInByte"] isEqual:@150000] && [meta[@"model"] isEqual:@"iPhone 4"] &&
            !meta[@"latitude"] && !meta[@"longitude"] && !meta[@"originalPath"] && !meta[@"lensModel"],@"Metadata whitelist");
        PhotoReader read = ^NSUInteger(uint8_t *b,long long pos,NSUInteger n) {
            b[0] = "abc"[pos]; return 1;
        };
        check(DockMatchesChecksum(@"qZk+NkcGgWq6PiVxeFDCbJzQ2J0=",3,read),@"Matching original");
        check(!DockMatchesChecksum(@"aaaaaaaaaaaaaaaaaaaaaaaaaaaa",3,read),@"Wrong local image");
        check(!DockMatchesChecksum(@"qZk+NkcGgWq6PiVxeFDCbJzQ2J0=",3,^NSUInteger(uint8_t *b,long long pos,NSUInteger n){return 0;}),@"Short read");
        NSMutableArray *ids = [NSMutableArray array];
        for (int i=0;i<110;i++) [ids addObject:NSUUID.UUID.UUIDString];
        NSArray *top = [ids subarrayWithRange:NSMakeRange(1,40)];
        Gallery *a = [[Gallery new] merging:page(top,@"cursor1") append:NO preserveTail:NO];
        Gallery *b = [a merging:page([ids subarrayWithRange:NSMakeRange(40,41)],@"cursor2") append:YES preserveTail:NO];
        check(b.ids.count==80 && [[b changesFrom:a][@"insert"] count]==40,@"Duplicate boundary");
        Gallery *c = [b merging:page([ids subarrayWithRange:NSMakeRange(0,40)],@"newFirst") append:NO preserveTail:YES];
        check(c.ids.count==81 && [c.next isEqual:@"cursor2"] && [[c changesFrom:b][@"insert"] isEqual:[NSIndexSet indexSetWithIndex:0]],@"Prefix insertion");
        Gallery *d = [c merging:page(@[ids[0],ids[2]],nil) append:NO preserveTail:YES];
        check(d.ids.count==2 && [[d changesFrom:c][@"remove"] count]==79 && !d.next,@"Revision deletion");
        Gallery *e = [d merging:page(@[ids[2],ids[0]],nil) append:NO preserveTail:YES];
        check(![e changesFrom:d],@"Unsafe reorder animation");
        NSData *archive = [c archiveIncluding:^BOOL(NSString *uid,NSString *revision){ return YES; }];
        Gallery *cached = [Gallery restore:archive available:^BOOL(NSString *uid,NSString *revision){return [uid isEqual:ids[3]];}];
        check([cached.ids isEqual:@[ids[3]]] && [cached.details[ids[3]][@"width"] isEqual:@1024] && !cached.next,@"Offline rows");
        Gallery *restart = [[Gallery new] merging:page([ids subarrayWithRange:NSMakeRange(0,40)],@"live") append:NO preserveTail:NO];
        check([[[restart keepingCachedTail:c] ids] isEqual:c.ids] && [[d keepingCachedTail:c] ids].count==2,@"Partial refresh lost offline pages or retained deleted rows");
        check(![Gallery restore:[NSData data] available:nil],@"Empty index");
        puts("Server addresses, checksum matching, EXIF filtering, incremental updates, pagination and offline index passed.");
    }
}
