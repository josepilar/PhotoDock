#import "Server.h"

NSString *DockServerRoot(NSString *address) {
    NSString *s = [address stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (!s.length || [s rangeOfCharacterFromSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]].location!=NSNotFound ||
        [s rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@"?#@\\"]].location!=NSNotFound) return nil;
    NSURL *url = [NSURL URLWithString:s];
    NSString *scheme = url.scheme.lowercaseString;
    if (!([scheme isEqual:@"http"] || [scheme isEqual:@"https"]) || !url.host.length || url.user || url.password) return nil;
    if (url.port && (url.port.integerValue<1 || url.port.integerValue>65535)) return nil;
    NSRange separator = [s rangeOfString:@"://"];
    if (separator.location==NSNotFound) return nil;
    NSString *host = [[[s substringFromIndex:NSMaxRange(separator)] componentsSeparatedByString:@"/"] objectAtIndex:0];
    if (!host.length || [host hasSuffix:@":"] || [host rangeOfString:@"%"].location!=NSNotFound) return nil;
    NSRange colon = [host rangeOfString:@":" options:NSBackwardsSearch];
    if (colon.location!=NSNotFound && ![host hasSuffix:@"]"]) {
        NSString *port = [host substringFromIndex:NSMaxRange(colon)];
        if ([port rangeOfCharacterFromSet:[NSCharacterSet.decimalDigitCharacterSet invertedSet]].location!=NSNotFound) return nil;
    }
    NSString *path = [s substringFromIndex:NSMaxRange(separator)+host.length];
    while ([path hasSuffix:@"/"]) path = [path substringToIndex:path.length-1];
    if (![path hasSuffix:@"/api"]) path = [path stringByAppendingString:@"/api"];
    return [NSString stringWithFormat:@"%@://%@%@",scheme,host.lowercaseString,path];
}
NSString *DockServerAddress(NSString *root) {
    return [root hasSuffix:@"/api"] ? [root substringToIndex:root.length-4] : root;
}

// Only keep fields used by the viewer. Exclude server paths, people and GPS.
NSDictionary *DockMetadata(NSDictionary *asset) {
    NSMutableDictionary *result = [NSMutableDictionary dictionary];
    NSDictionary *exif = [asset[@"exifInfo"] isKindOfClass:[NSDictionary class]] ? asset[@"exifInfo"] : @{};
    for (NSString *key in @[@"originalFileName",@"checksum",@"fileCreatedAt",@"localDateTime",@"dateTimeOriginal",
                             @"make",@"model",@"lensModel",@"exposureTime"]) {
        id v = exif[key] ?: asset[key];
        if ([v isKindOfClass:[NSString class]] && [v length] && [v length]<512) result[key] = v;
    }
    for (NSString *key in @[@"width",@"height",@"isEdited",@"exifImageWidth",@"exifImageHeight",@"fileSizeInByte",
                             @"iso",@"fNumber",@"focalLength"]) {
        id v = exif[key] ?: asset[key];
        if ([v isKindOfClass:[NSNumber class]]) result[key] = v;
    }
    return result;
}

#import <CommonCrypto/CommonDigest.h>

// Immich identifies original files by a Base64-encoded SHA-1 digest. iOS 6
// has no NSData Base64 API. Compare the 20 bytes in Immich's wire format.
BOOL DockMatchesChecksum(NSString *checksum, long long length, PhotoReader reader) {
    if (length<=0 || checksum.length!=28) return NO;
    CC_SHA1_CTX context;
    CC_SHA1_Init(&context);
    uint8_t buffer[32768];
    for (long long offset=0; offset<length;) {
        NSUInteger count = (NSUInteger)MIN((long long)sizeof(buffer),length-offset);
        NSUInteger got = reader(buffer,offset,count);
        if (!got || got>count) return NO;
        CC_SHA1_Update(&context,buffer,(CC_LONG)got);
        offset += got;
    }
    unsigned char digest[21] = {0};
    CC_SHA1_Final(digest,&context);
    static const char alphabet[] = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    char encoded[29] = {0};
    for (int i=0; i<7; i++) {
        unsigned value = digest[3*i]<<16 | digest[3*i+1]<<8 | digest[3*i+2];
        for (int j=0; j<4; j++) encoded[4*i+j] = alphabet[(value>>(18-6*j))&63];
    }
    encoded[27] = '=';
    return [checksum isEqual:[NSString stringWithUTF8String:encoded]];
}
