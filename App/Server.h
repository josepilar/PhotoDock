#import <Foundation/Foundation.h>

NSString *DockServerRoot(NSString *address);
NSString *DockServerAddress(NSString *root);
NSDictionary *DockMetadata(NSDictionary *asset);
#import "FerryAPI.h"
BOOL DockMatchesChecksum(NSString *checksum, long long length, PhotoReader reader);
