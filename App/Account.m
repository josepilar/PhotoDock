#import "Account.h"
#import <Security/Security.h>
#import <SystemConfiguration/CaptiveNetwork.h>

NSString *DockNetwork(void) {
    NSDictionary *info = CFBridgingRelease(CNCopyCurrentNetworkInfo(CFSTR("en0")));
    return info[(__bridge NSString *)kCNNetworkInfoKeySSID];
}
NSString *DockSupport(void) {
    NSString *dir = [NSHomeDirectory() stringByAppendingPathComponent:@"Library/Application Support/PhotoFerry"];
    [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES
        attributes:@{NSFilePosixPermissions:@0700} error:NULL];
    [[NSURL fileURLWithPath:dir] setResourceValue:@YES forKey:NSURLIsExcludedFromBackupKey error:NULL];
    return dir;
}
NSString *DockSavedRoot(void) {
    return [[NSUserDefaults standardUserDefaults] stringForKey:@"serverRoot"] ?: @"";
}
static NSDictionary *credential(NSString *identifier) {
    return @{(__bridge id)kSecClass:(__bridge id)kSecClassGenericPassword,
             (__bridge id)kSecAttrService:@"local.photoferry.legacy",
             (__bridge id)kSecAttrAccount:identifier};
}
static NSString *protectedPath(NSString *identifier) {
    return [DockSupport() stringByAppendingPathComponent:[@"key-" stringByAppendingString:identifier]];
}
static NSString *readKey(NSString *identifier) {
    NSData *data = [NSData dataWithContentsOfFile:protectedPath(identifier)];
    if (!data) {
        NSMutableDictionary *query = [credential(identifier) mutableCopy];
        query[(__bridge id)kSecReturnData] = @YES;
        CFTypeRef result = NULL;
        if (SecItemCopyMatching((__bridge CFDictionaryRef)query,&result)==errSecSuccess)
            data = CFBridgingRelease(result);
    }
    return data ? [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] : nil;
}
static void forgetKey(NSString *identifier) {
    if (!identifier.length) return;
    SecItemDelete((__bridge CFDictionaryRef)credential(identifier));
    [[NSFileManager defaultManager] removeItemAtPath:protectedPath(identifier) error:NULL];
}
FerryAPI *DockClient(NSString *root,NSString *key,NSString *ssid) {
    FerryAPI *api = [[FerryAPI alloc] initWithRoot:root key:key];
    api.allowed = ^BOOL{ return ssid.length && [ssid isEqualToString:DockNetwork()]; };
    return api;
}
FerryAPI *DockSavedClient(void) {
    NSUserDefaults *prefs = NSUserDefaults.standardUserDefaults;
    NSString *ssid = [prefs stringForKey:@"wifi"], *account = [prefs stringForKey:@"account"];
    if (!ssid.length || !account.length) return nil;
    NSString *identifier = [prefs stringForKey:@"credentialID"], *root = DockSavedRoot();
    if (!identifier.length || !root.length || ![account isEqual:identifier] ||
        ![root isEqual:[prefs stringForKey:@"credentialRoot"]]) return nil;
    NSString *key = readKey(identifier);
    return key.length ? DockClient(root,key,ssid) : nil;
}
BOOL DockSaveConnection(FerryAPI *api,NSString *ssid) {
    NSUserDefaults *prefs = NSUserDefaults.standardUserDefaults;
    NSString *old = [prefs stringForKey:@"credentialID"];
    NSString *identifier = [[NSUUID UUID] UUIDString];
    NSData *bytes = [api.key dataUsingEncoding:NSUTF8StringEncoding];
    NSMutableDictionary *item = [credential(identifier) mutableCopy];
    item[(__bridge id)kSecAttrAccessible] = (__bridge id)kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly;
    item[(__bridge id)kSecValueData] = bytes;
    if (SecItemAdd((__bridge CFDictionaryRef)item,NULL)!=errSecSuccess) {
        NSString *path = protectedPath(identifier);
        if (![bytes writeToFile:path options:NSDataWritingAtomic|NSDataWritingFileProtectionCompleteUntilFirstUserAuthentication error:NULL]) return NO;
        [NSFileManager.defaultManager setAttributes:@{NSFilePosixPermissions:@0600} ofItemAtPath:path error:NULL];
    }
    if (![readKey(identifier) isEqual:api.key]) { forgetKey(identifier); return NO; }
    // Replace the saved connection only after the new key has been verified and stored.
    [prefs setObject:identifier forKey:@"credentialID"];
    [prefs setObject:identifier forKey:@"account"];
    [prefs setObject:api.root forKey:@"credentialRoot"];
    [prefs setObject:api.root forKey:@"serverRoot"];
    [prefs setObject:ssid forKey:@"wifi"];
    [prefs synchronize];
    forgetKey(old);
    return YES;
}
void DockDisconnect(void) {
    NSUserDefaults *prefs = NSUserDefaults.standardUserDefaults;
    forgetKey([prefs stringForKey:@"credentialID"]);
    for (NSString *key in @[@"credentialID",@"credentialRoot",@"account",@"wifi",@"automatic"]) [prefs removeObjectForKey:key];
    [prefs synchronize];
}
