#import "Server.h"

NSString *DockNetwork(void);
NSString *DockSupport(void);
NSString *DockSavedRoot(void);
FerryAPI *DockClient(NSString *root,NSString *key,NSString *ssid);
FerryAPI *DockSavedClient(void);
BOOL DockSaveConnection(FerryAPI *api, NSString *ssid);
void DockDisconnect(void);
