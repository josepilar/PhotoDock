#import "Gallery.h"

@implementation Gallery
- (instancetype)init {
    if ((self = [super init])) { _ids = @[]; _versions = @{}; _details = @{}; }
    return self;
}
- (Gallery *)merging:(NSDictionary *)page append:(BOOL)append preserveTail:(BOOL)keep {
    Gallery *result = [Gallery new];
    NSArray *fresh = page[@"ids"];
    id next = page[@"next"]==[NSNull null] ? nil : page[@"next"];
    NSMutableOrderedSet *ordered = [NSMutableOrderedSet orderedSetWithArray:append ? _ids : @[]];
    [ordered addObjectsFromArray:fresh];
    // A refresh after an upload usually adds a prefix. Keep previously paged
    // photos only when the overlap is contiguous and in the same order.
    BOOL retain = append;
    if (!append && keep && next && fresh.count && _ids.count) {
        NSUInteger start = [fresh indexOfObject:_ids[0]];
        if (start!=NSNotFound && fresh.count-start<=_ids.count &&
            [[fresh subarrayWithRange:NSMakeRange(start,fresh.count-start)] isEqual:
             [_ids subarrayWithRange:NSMakeRange(0,fresh.count-start)]]) {
            [ordered addObjectsFromArray:_ids];
            retain = YES;
            if (_ids.count>fresh.count-start) next = _next;
        }
    }
    NSMutableDictionary *versions = retain ? [_versions mutableCopy] : [NSMutableDictionary dictionary];
    NSMutableDictionary *details = retain ? [_details mutableCopy] : [NSMutableDictionary dictionary];
    [versions addEntriesFromDictionary:page[@"versions"]];
    [details addEntriesFromDictionary:page[@"details"] ?: @{}];
    result->_ids = [ordered.array copy];
    result->_versions = [versions copy];
    result->_details = [details copy];
    result->_next = next;
    return result;
}
- (NSDictionary *)changesFrom:(Gallery *)old {
    NSMutableIndexSet *insert = [NSMutableIndexSet indexSet], *remove = [NSMutableIndexSet indexSet];
    NSUInteger previous = 0, current = 0;
    while (previous<old.ids.count || current<_ids.count) {
        NSString *a = previous<old.ids.count ? old.ids[previous] : nil;
        NSString *b = current<_ids.count ? _ids[current] : nil;
        if ([a isEqual:b]) { previous++; current++; }
        else if (a && !_versions[a]) [remove addIndex:previous++];
        else if (b && !old.versions[b]) [insert addIndex:current++];
        else return nil; // Reordered rather than inserted or removed.
    }
    return @{@"insert":insert,@"remove":remove};
}
- (Gallery *)keepingCachedTail:(Gallery *)cached {
    if (!_next || !cached.ids.count || !_ids.count) return self;
    // A partial response says nothing about older pages. Use the last shared
    // row as an anchor in the offline index, never as the live page cursor.
    NSUInteger anchor = NSNotFound;
    for (NSString *uid in _ids.reverseObjectEnumerator) {
        if (!cached.versions[uid]) continue;
        anchor = [cached.ids indexOfObject:uid];
        break;
    }
    if (anchor==NSNotFound || anchor+1==cached.ids.count) return self;
    NSMutableArray *ids = [_ids mutableCopy];
    NSMutableDictionary *versions = [_versions mutableCopy], *details = [_details mutableCopy];
    for (NSUInteger i=anchor+1; i<cached.ids.count; i++) {
        NSString *uid = cached.ids[i];
        if (versions[uid]) continue;
        [ids addObject:uid];
        versions[uid] = cached.versions[uid];
        details[uid] = cached.details[uid];
    }
    Gallery *result = [Gallery new];
    result->_ids = [ids copy];
    result->_versions = [versions copy];
    result->_details = [details copy];
    return result;
}
- (NSData *)archiveIncluding:(BOOL (^)(NSString *,NSString *))include {
    NSMutableArray *rows = [NSMutableArray array];
    for (NSString *uid in _ids) {
        NSString *revision = _versions[uid];
        if (revision.length && include(uid,revision)) [rows addObject:@[uid,revision,_details[uid] ?: @{}]];
    }
    return [NSPropertyListSerialization dataWithPropertyList:rows format:NSPropertyListBinaryFormat_v1_0 options:0 error:NULL];
}
+ (Gallery *)restore:(NSData *)archive available:(BOOL (^)(NSString *,NSString *))available {
    if (!archive.length) return nil;
    id rows = [NSPropertyListSerialization propertyListWithData:archive options:0 format:NULL error:NULL];
    if (![rows isKindOfClass:[NSArray class]]) return nil;
    NSMutableArray *ids = [NSMutableArray array];
    NSMutableDictionary *versions = [NSMutableDictionary dictionary], *details = [NSMutableDictionary dictionary];
    for (NSArray *row in rows) {
        if (![row isKindOfClass:[NSArray class]] || row.count!=3 ||
            ![row[0] isKindOfClass:[NSString class]] || ![[NSUUID alloc] initWithUUIDString:row[0]] ||
            ![row[1] isKindOfClass:[NSString class]] || ![row[2] isKindOfClass:[NSDictionary class]]) continue;
        if (versions[row[0]] || !available(row[0],row[1])) continue;
        BOOL valid = YES;
        for (id value in [row[2] allValues])
            if (![value isKindOfClass:[NSString class]] && ![value isKindOfClass:[NSNumber class]]) valid = NO;
        if (!valid) continue;
        [ids addObject:row[0]];
        versions[row[0]] = row[1];
        details[row[0]] = row[2];
    }
    Gallery *gallery = [Gallery new];
    gallery->_ids = [ids copy];
    gallery->_versions = [versions copy];
    gallery->_details = [details copy];
    return gallery;
}
@end
