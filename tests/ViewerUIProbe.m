// Standalone UIKit smoke test for the device. Uses the app's own artwork.
// No UIApplicationMain, window, credentials, user photos or network calls.
#import "Picture.h"
#import "ProbeMemory.h"
#import "Preview.h"
#import "PhotoPage.h"
#import "Thumbnails.h"
#import "Details.h"
#import "Settings.h"
#import "Gallery.h"
#import "Backup.h"
#import "LocalPhotos.h"
#import <QuartzCore/QuartzCore.h>

@interface ViewerFixture : FerryAPI
@property(nonatomic) NSUInteger tileAttempts;
@property(nonatomic, strong) NSMutableArray *requests;
@end
@implementation ViewerFixture
- (FerryTransfer *)photo:(NSString *)identifier preview:(BOOL)preview reply:(FerryReply)reply {
    NSData *data = [NSData dataWithContentsOfFile:@"/Applications/PhotoFerry.app/Default@2x.png"];
    if (preview) [_requests addObject:identifier];
    if (!preview && ++_tileAttempts==1) data = [NSData data];
    dispatch_async(dispatch_get_main_queue(), ^{ reply(data,nil); });
    return [FerryTransfer new];
}
@end
@interface LocalFixture : LocalPhotos
@end
@implementation LocalFixture
- (void)load:(NSDictionary *)metadata reply:(void (^)(UIImage *))reply {
    reply([UIImage imageWithContentsOfFile:@"/Applications/PhotoFerry.app/Default@2x.png"]);
}
@end

@interface Photos (TestGrid)
- (void)applyGallery:(Gallery *)gallery;
@end
@interface Connection (TestAddress)
- (void)addressChanged;
@end
@interface GridFixture : Photos
@end
@implementation GridFixture
- (void)diskUsage:(void (^)(unsigned long long bytes))reply { reply(23873600); }
@end

@interface Picture (Probe)
- (void)toggleControls;
- (PhotoPage *)current;
- (void)settle;
- (void)playSlides;
- (void)advanceSlide;
- (void)closeViewer;
@end

static void render(UIView *view, NSString *name) {
    [view layoutIfNeeded];
    UIGraphicsBeginImageContextWithOptions(view.bounds.size,YES,2);
    [view.layer renderInContext:UIGraphicsGetCurrentContext()];
    NSData *png = UIImagePNGRepresentation(UIGraphicsGetImageFromCurrentImageContext());
    UIGraphicsEndImageContext();
    NSCAssert([png writeToFile:name atomically:YES],@"render failed");
}
static void pump(NSTimeInterval delay) {
    NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:delay];
    while (limit.timeIntervalSinceNow>0)
        CFRunLoopRunInMode(kCFRunLoopDefaultMode,0.01,false);
}
static void showTable(UITableViewController *table, NSString *filename) {
    table.view.frame = CGRectMake(0,0,320,416);
    [table.tableView reloadData];
    [table.tableView layoutIfNeeded];
    render(table.view,filename);
}
static void checkScreens(void) {
    GridFixture *grid = [GridFixture new];
    grid.view.frame = CGRectMake(0,0,320,416);
    Gallery *first = [[Gallery new] merging:@{@"ids":@[@"a",@"b"],@"versions":@{@"a":@"v1",@"b":@"v2"},@"next":@2} append:NO preserveTail:NO];
    [grid applyGallery:first];
    UICollectionView *collection = [grid valueForKey:@"grid"];
    [collection layoutIfNeeded];
    NSCAssert([collection numberOfItemsInSection:0]==2,@"grid contents");
    UIRefreshControl *pull = [grid valueForKey:@"pull"];
    NSCAssert(!grid.navigationItem.rightBarButtonItem && grid.navigationItem.leftBarButtonItem,@"gallery navigation buttons");
    NSCAssert(pull.superview==collection && collection.alwaysBounceVertical &&
              [[pull actionsForTarget:grid forControlEvent:UIControlEventValueChanged] containsObject:@"refresh"],@"pull to refresh");
    Gallery *second = [first merging:@{@"ids":@[@"b",@"c"],@"versions":@{@"b":@"v2",@"c":@"v3"}} append:YES preserveTail:NO];
    [grid applyGallery:second];
    NSCAssert([collection numberOfItemsInSection:0]==3,@"grid pagination");
    ViewerFixture *api = [ViewerFixture new];
    api.requests = [NSMutableArray array];
    PhotoPage *local = [[PhotoPage alloc] initWithThumbnail:nil];
    local.frame = grid.view.bounds;
    [local layoutIfNeeded];
    [local load:@"a" from:api local:[LocalFixture new] metadata:@{}];
    NSCAssert(local.preview && !api.requests.count,@"local original started a download");
    Settings *settings = [Settings new];
    settings.photos = grid;
    showTable(settings,@"settings.png");
    NSCAssert(settings.tableView.numberOfSections==3,@"settings groups");
    Connection *connection = [Connection new];
    connection.connected = YES;
    showTable(connection,@"server.png");
    UITextField *key = [connection valueForKey:@"field"];
    NSCAssert(key.secureTextEntry && !key.text.length,@"saved key was put in editor");
    key.text = @"test";
    UITextField *address = [connection valueForKey:@"address"];
    address.text = @"https://other.example";
    // No UIApplication event dispatcher in an offscreen command-line test.
    NSCAssert([[address actionsForTarget:connection forControlEvent:UIControlEventEditingChanged] containsObject:@"addressChanged"],@"missing address handler");
    [connection addressChanged];
    NSCAssert(!key.text.length,@"credential crossed servers");
    NSDictionary *info = @{@"originalFileName":@"EXAMPLE.JPG",@"fileSizeInByte":@1984563,
        @"fileCreatedAt":@"2012-09-19T12:00:00Z",@"width":@2592,@"height":@1936,
        @"model":@"iPhone 4",@"make":@"Apple",@"exposureTime":@"1/60",@"iso":@100,@"fNumber":@2.8};
    showTable([Details photo:info],@"details.png");
    showTable([Details history:@{@"success":[NSDate date],@"pending":@2,@"failed":@0,
             @"runs":@[@{@"date":[NSDate date],@"count":@2}]}],@"history.png");
    puts("Native settings, key isolation, grid, backup history and photo info passed.");
}
static void checkLayouts(void) {
    CGSize sizes[] = {{320,480},{320,568},{375,667},{414,736}};
    NSArray *ids = @[@"a",@"b",@"c",@"d",@"e",@"f"];
    Gallery *photos = [[Gallery new] merging:@{@"ids":ids,@"versions":@{}}
                                     append:NO preserveTail:NO];
    GridFixture *grid = [GridFixture new];
    (void)grid.view;
    [grid applyGallery:photos];
    UICollectionView *collection = [grid valueForKey:@"grid"];
    for (int i=0;i<4;i++) {
        CGSize s = sizes[i];
        grid.view.frame = CGRectMake(0,0,s.width,s.height-64);
        [grid viewDidLayoutSubviews];
        [collection layoutIfNeeded];
        NSUInteger columns = i<2 ? 4 : 5;
        NSCAssert(collection.bounds.size.width==s.width &&
                  collection.bounds.size.height==s.height-108,@"grid clipped by bars");
        UICollectionViewLayoutAttributes *last = [collection layoutAttributesForItemAtIndexPath:
            [NSIndexPath indexPathForItem:columns-1 inSection:0]];
        UICollectionViewLayoutAttributes *next = [collection layoutAttributesForItemAtIndexPath:
            [NSIndexPath indexPathForItem:columns inSection:0]];
        NSCAssert(last && next && CGRectGetMinY(last.frame)==4 &&
                  CGRectGetMaxX(last.frame)<=s.width && CGRectGetMinY(next.frame)>CGRectGetMaxY(last.frame),
                  @"wrong number of columns");
    }
    puts("UIKit grid layouts passed at 320x480, 320x568, 375x667 and 414x736.");
}

static void checkCompactViewer(void) {
    simulatedMB = 256;
    ViewerFixture *api = [ViewerFixture new];
    api.requests = [NSMutableArray array];
    Picture *viewer = [[Picture alloc] initWithAPI:api items:@[@"a",@"b",@"c",@"d"] index:1];
    viewer.view.frame = CGRectMake(0,0,320,568);
    [viewer viewDidLayoutSubviews];
    pump(0.7);
    NSCAssert(viewer.current.preview && [api.requests isEqual:@[@"b"]],@"prefetch on compact device");
    UIScrollView *pager = [viewer valueForKey:@"pager"];
    [pager setContentOffset:CGPointMake(2*pager.bounds.size.width,0) animated:NO];
    [viewer settle];
    pump(0.7);
    NSCAssert((viewer.current.preview && [api.requests isEqual:@[@"b",@"c"]]),@"compact swipe did not load the photo");
    for (PhotoPage *page in [[viewer valueForKey:@"pages"] allValues])
        NSCAssert(page==viewer.current || !page.preview,@"retained a large neighbor");
    for (NSValue *value in @[[NSValue valueWithCGSize:CGSizeMake(568,320)],
                              [NSValue valueWithCGSize:CGSizeMake(375,667)],
                              [NSValue valueWithCGSize:CGSizeMake(736,414)]]) {
        CGSize size = value.CGSizeValue;
        viewer.view.frame = (CGRect){CGPointZero,size};
        [viewer viewDidLayoutSubviews];
        NSCAssert(CGSizeEqualToSize(viewer.current.frame.size,size) &&
                  [viewer.navigationItem.title isEqual:@"3 of 4"],@"rotation lost current page");
    }
    simulatedMB = 0;
    puts("Compact swipe, rotation and single preview retention passed.");
}

static void visit(Picture *viewer, NSUInteger index) {
    UIScrollView *pager = [viewer valueForKey:@"pager"];
    [pager setContentOffset:CGPointMake(index*pager.bounds.size.width,0) animated:NO];
    [viewer settle];
}
static void checkViewerCache(void) {
    simulatedMB = 512;
    ViewerFixture *api = [ViewerFixture new];
    api.requests = [NSMutableArray array];
    NSArray *items = @[@"a",@"b",@"c",@"d"];
    Picture *viewer = [[Picture alloc] initWithAPI:api items:items index:0];
    viewer.view.frame = CGRectMake(0,0,320,480);
    [viewer viewDidLayoutSubviews];
    pump(0.8);
    UIImage *first = viewer.current.preview;
    NSCAssert(first,@"first photo failed");
    for (int i=1; i<=3; i++) { visit(viewer,i); pump(0.4); }
    NSCAssert(api.requests.count==4 && ![viewer valueForKey:@"pages"][@0],@"page was not recycled");
    visit(viewer,2);
    visit(viewer,1);
    visit(viewer,0);
    NSCAssert(viewer.current.preview==first && ![[viewer.current valueForKey:@"spinner"] isAnimating],
              @"revisiting a decoded preview showed the spinner");
    NSCAssert(api.requests.count==4,@"swiping back repeated a network request");
    [viewer viewWillDisappear:NO]; // A temporary sheet should preserve the session.
    [viewer viewDidDisappear:NO];
    NSCAssert([[viewer valueForKey:@"recentImages"] objectForKey:@"a"]==first,@"info discarded preview");
    [viewer closeViewer];
    [viewer viewDidDisappear:NO];
    NSCAssert(![viewer valueForKey:@"recentImages"] && ![viewer valueForKey:@"previewData"] &&
              ![[viewer valueForKey:@"pages"] count],@"closed viewer retained images");

    // Tiny RAM budgets force a real disk write and a hit on the temporary copy.
    simulatedMB = 256;
    [api.requests removeAllObjects];
    viewer = [[Picture alloc] initWithAPI:api items:items index:0];
    [viewer setValue:[[DockPreviewCache alloc] initWithByteLimit:1] forKey:@"recentImages"];
    DockPreviewCache *compressed = [DockPreviewCache compressedCache];
    [compressed setValue:@1 forKey:@"limit"];
    [viewer setValue:compressed forKey:@"previewData"];
    viewer.view.frame = CGRectMake(0,0,320,480);
    [viewer viewDidLayoutSubviews];
    pump(0.5);
    visit(viewer,1); pump(0.5);
    visit(viewer,0); pump(0.5);
    NSCAssert((viewer.current.preview && [api.requests isEqual:@[@"a",@"b"]]),@"disk preview cache miss");
    NSString *directory = [compressed valueForKeyPath:@"storage.directory"];
    NSCAssert([NSFileManager.defaultManager fileExistsAtPath:directory],@"missing temporary previews");
    [viewer didReceiveMemoryWarning];
    pump(0.2);
    NSCAssert(![NSFileManager.defaultManager fileExistsAtPath:directory],@"temporary previews survived purge");
    NSCAssert(![viewer valueForKey:@"recentImages"] && ![viewer valueForKey:@"previewData"] && viewer.current.preview,
              @"memory warning did not preserve just the active photo");
    simulatedMB = 0;
    puts("Backtracking loaded four photos once, skipped the spinner, reused a preview from disk and cleared on exit or memory pressure.");
}

// UIApplicationMain normally initializes the font service on iOS 6.
extern void UIApplicationInitialize(void);
int main(void) {
    @autoreleasepool {
        @try {
            UIApplicationInitialize();
            [UIView setAnimationsEnabled:NO];
            ViewerFixture *api = [ViewerFixture new];
            NSString *folder = [NSTemporaryDirectory() stringByAppendingPathComponent:[[NSUUID UUID] UUIDString]];
            Thumbnails *tiles = [[Thumbnails alloc] initWithAPI:api directory:folder];
            [tiles setDiskLimitMB:0];
            UIImage *fixture = [UIImage imageWithContentsOfFile:@"/Applications/PhotoFerry.app/DockIcon@2x.png"];
            NSData *local = DockTileFromImage(fixture.CGImage);
            [tiles rememberUpload:@"new" pixels:local];
            [tiles updateVersions:@{@"new":@"version"} replacing:YES];
            [tiles show:@[@"new"] ahead:@[]];
            pump(0.3);
            NSCAssert(api.tileAttempts==1 && local && [[tiles cached:@"new"] isEqual:local],@"immediate upload placeholder");
            pump(1.4);
            NSData *replacement = [tiles cached:@"new"];
            NSCAssert(api.tileAttempts==2 && replacement.length==DockBytes && ![replacement isEqual:local],@"delayed server tile");
            [tiles stopClearingDisk:YES];
            puts("Fresh upload fallback and replacement passed.");
            api.requests = [NSMutableArray array];
            Picture *viewer = [[Picture alloc] initWithAPI:api items:@[@"a",@"b",@"c",@"d"] index:1];
            viewer.view.frame = CGRectMake(0,0,320,480);
            [viewer viewWillAppear:NO];
            [viewer viewDidLayoutSubviews];
            [viewer viewDidAppear:NO];
            pump(0.8);
            UIScrollView *pager = [viewer valueForKey:@"pager"];
            UINavigationBar *top = [viewer valueForKey:@"top"];
            UIToolbar *bottom = [viewer valueForKey:@"bottom"];
            NSCAssert([top.topItem.title isEqual:@"2 of 4"] && top.translucent && bottom.translucent,@"missing overlay");
            NSCAssert(viewer.current.preview && pager.bounds.size.height==480,@"preview unavailable");
            CGRect before = viewer.current.frame;
            render(viewer.view,@"shown.png");
            pump(3.3);
            NSArray *expected = DockLowMemory() ? @[@"b"] : @[@"b",@"c",@"a"];
            NSCAssert([api.requests isEqual:expected],@"preview priority");
            NSCAssert(top.alpha==0 && bottom.alpha==0 && CGRectEqualToRect(before,viewer.current.frame),@"idle fade");
            render(viewer.view,@"hidden.png");
            [viewer toggleControls];
            NSCAssert(top.alpha==1 && bottom.alpha==1,@"reveal");
            [viewer toggleControls];
            NSCAssert(!top.userInteractionEnabled && !bottom.userInteractionEnabled,@"hidden overlay intercepts taps");
            [pager setContentOffset:CGPointMake(2*pager.bounds.size.width,0) animated:NO];
            [viewer settle];
            NSCAssert([top.topItem.title isEqual:@"3 of 4"] && top.alpha==0,@"page changed control state");
            [viewer toggleControls];
            viewer.view.frame = CGRectMake(0,0,480,320);
            [viewer viewDidLayoutSubviews];
            pump(0.3);
            NSCAssert([top.topItem.title isEqual:@"3 of 4"] && viewer.current.frame.size.width==480,@"landscape");
            render(viewer.view,@"landscape.png");
            PhotoPage *page = viewer.current;
            [page toggleZoomAt:CGPointMake(240,160)];
            pump(0.5);
            NSCAssert(page.zoomed && !pager.scrollEnabled && top.alpha==0,@"zoom must leave the photo free to pan");
            [page toggleZoomAt:CGPointMake(240,160)];
            pump(0.5);
            NSCAssert(!page.zoomed && pager.scrollEnabled,@"zoom out must restore horizontal paging");
            [viewer toggleControls];
            [viewer playSlides];
            NSCAssert(top.alpha==0 && [[viewer valueForKey:@"playing"] boolValue],@"slideshow start");
            [viewer advanceSlide];
            pump(0.7);
            NSCAssert([top.topItem.title isEqual:@"4 of 4"] && ![[viewer valueForKey:@"next"] isEnabled],@"last slide");
            [viewer toggleControls];
            NSCAssert(top.alpha==1 && ![[viewer valueForKey:@"playing"] boolValue],@"slideshow stop");
            [viewer didReceiveMemoryWarning];
            NSCAssert([[viewer valueForKey:@"pages"] count]==1,@"memory pressure retained extra previews");
            [viewer viewWillDisappear:NO];
            [viewer viewDidDisappear:NO];
            puts("Viewer UIKit checks passed.");
            checkScreens();
            checkLayouts();
            checkCompactViewer();
            checkViewerCache();
        } @catch (NSException *error) {
            fprintf(stderr,"UIKit probe: %s\n",error.reason.UTF8String);
            return 1;
        }
    }
}
