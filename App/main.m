#import "Account.h"
#import "Settings.h"

// Only the full-screen photo viewer rotates. The grid and forms use portrait layouts.
@interface PortraitNavigation : UINavigationController
@end
@implementation PortraitNavigation
- (NSUInteger)supportedInterfaceOrientations { return UIInterfaceOrientationMaskPortrait; }
@end

@interface FerryApp : UIResponder <UIApplicationDelegate>
@property(nonatomic, strong) UIWindow *window;
@property(nonatomic, strong) Photos *photos;
@property(nonatomic) BOOL connected;
@end
@implementation FerryApp
- (void)configure:(FerryAPI *)api automatic:(BOOL)automatic {
    NSUserDefaults *prefs = [NSUserDefaults standardUserDefaults];
    [prefs setBool:automatic forKey:@"automatic"];
    [prefs synchronize];
    _connected = YES;
    NSLog(@"PhotoDock connected");
    [_photos connect:api automatic:automatic ledger:[DockSupport() stringByAppendingPathComponent:[prefs stringForKey:@"account"]]];
}
- (UINavigationController *)form {
    __weak FerryApp *weak = self;
    ConnectionChange apply = ^(FerryAPI *api,BOOL automatic){
        FerryApp *app = weak;
        if (!api) {
            [app.photos disconnect];
            app.connected = NO;
            DockDisconnect();
            [app.photos dismissViewControllerAnimated:NO completion:^{
                app.window.rootViewController = [app form];
            }];
            return;
        }
        void (^setup)(void) = ^{ [app configure:api automatic:automatic]; };
        if (app.connected) [app.photos dismissViewControllerAnimated:YES completion:setup];
        else {
            app.window.rootViewController = [[PortraitNavigation alloc] initWithRootViewController:app.photos];
            setup();
        }
    };
    if (_connected) {
        Settings *settings = [Settings new];
        settings.photos = _photos;
        settings.apply = apply;
        return [[PortraitNavigation alloc] initWithRootViewController:settings];
    }
    Connection *setup = [Connection new];
    setup.apply = apply;
    return [[PortraitNavigation alloc] initWithRootViewController:setup];
}
- (BOOL)application:(UIApplication *)app didFinishLaunchingWithOptions:(NSDictionary *)opts {
    [NSURLCache setSharedURLCache:[[NSURLCache alloc] initWithMemoryCapacity:0 diskCapacity:0 diskPath:nil]];
    NSFileManager *fm = [NSFileManager defaultManager];
    for (NSString *file in [fm contentsOfDirectoryAtPath:NSTemporaryDirectory() error:NULL])
        if ([file hasPrefix:@"ferry-"]) [fm removeItemAtPath:[NSTemporaryDirectory() stringByAppendingPathComponent:file] error:NULL];
    _window = [[UIWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
    _photos = [Photos new];
    __weak FerryApp *weak = self;
    _photos.settings = ^{ [weak.photos presentViewController:[weak form] animated:YES completion:nil]; };
    NSUserDefaults *prefs = [NSUserDefaults standardUserDefaults];
    FerryAPI *api = DockSavedClient();
    if (api) {
        _window.rootViewController = [[PortraitNavigation alloc] initWithRootViewController:_photos];
        [self configure:api automatic:[prefs boolForKey:@"automatic"]];
    } else _window.rootViewController = [self form];
    [_window makeKeyAndVisible];
    NSLog(@"PhotoDock 1.6.1 ready");
    return YES;
}
- (void)applicationWillEnterForeground:(UIApplication *)app { if (_connected) [_photos resume]; }
@end

int main(int argc, char **argv) {
    @autoreleasepool { return UIApplicationMain(argc, argv, nil, NSStringFromClass([FerryApp class])); }
}
