#import "Classic.h"
#import "Photos.h"
#import "Device.h"
#import "Picture.h"
#import "Thumbnails.h"
#import "Backup.h"
#import "Gallery.h"
#import <AssetsLibrary/AssetsLibrary.h>

@interface Tile : UICollectionViewCell
@property(nonatomic, strong) UIImageView *image;
@property(nonatomic, strong) UILabel *error;
@property(nonatomic, copy) NSString *identifier;
- (void)display:(NSData *)pixels;
@end
@implementation Tile
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.backgroundColor = [UIColor colorWithWhite:0.9 alpha:1];
        _image = [[UIImageView alloc] initWithFrame:self.contentView.bounds];
        _image.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        _image.clipsToBounds = YES;
        _image.contentMode = UIViewContentModeScaleAspectFill;
        [self.contentView addSubview:_image];
        _error = [[UILabel alloc] initWithFrame:self.contentView.bounds];
        _error.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        _error.text = @"…";
        _error.textColor = [UIColor grayColor];
        _error.textAlignment = NSTextAlignmentCenter;
        _error.backgroundColor = [UIColor clearColor];
        [self.contentView addSubview:_error];
        self.isAccessibilityElement = YES;
        self.accessibilityTraits = UIAccessibilityTraitButton | UIAccessibilityTraitImage;
    }
    return self;
}
- (void)display:(NSData *)pixels {
    CGImageRef image = DockCreateThumbnail(pixels);
    _image.image = image ? [UIImage imageWithCGImage:image scale:2 orientation:UIImageOrientationUp] : nil;
    _error.hidden = image!=NULL;
    if (image) CGImageRelease(image);
}
- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    self.image.alpha = highlighted ? 0.55 : 1;
}
- (void)prepareForReuse {
    [super prepareForReuse];
    _identifier = nil;
    _image.image = nil;
}
@end

@interface Photos () <UICollectionViewDataSource, UICollectionViewDelegateFlowLayout>
@property(nonatomic, strong) FerryAPI *api;
@property(nonatomic, strong) Backup *backup;
@property(nonatomic, strong) UICollectionView *grid;
@property(nonatomic, strong) Gallery *gallery;
@property(nonatomic, strong) UIRefreshControl *pull;
@property(nonatomic, weak) UIButton *footer;
@property(nonatomic) BOOL live, offline, rebuildIndex;
@property(nonatomic) NSUInteger cacheGeneration;
@property(nonatomic, strong) Thumbnails *thumbnails;
@property(nonatomic) BOOL tilesScheduled;
@property(nonatomic) NSInteger firstRow;
@property(nonatomic, strong) UIProgressView *progress;
@property(nonatomic, strong) UILabel *status;
@property(nonatomic, strong) UIButton *notice;
@property(nonatomic, strong) UIBarButtonItem *sync;
@property(nonatomic, strong) FerryTransfer *search;
@property(nonatomic, strong) NSTimer *retry;
@property(nonatomic) BOOL automatic, reloadOnReturn, failedPage;
@end

@implementation Photos
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"PhotoDock";
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"Settings" style:UIBarButtonItemStyleBordered target:self action:@selector(openSettings)];
    _gallery = [Gallery new];
    CGRect b = self.view.bounds;
    UICollectionViewFlowLayout *layout = [UICollectionViewFlowLayout new];
    CGFloat side = DockTileSide(b.size.width);
    layout.itemSize = CGSizeMake(side,side);
    layout.sectionInset = UIEdgeInsetsMake(4,4,4,4);
    layout.minimumLineSpacing = layout.minimumInteritemSpacing = 4;
    _grid = [[UICollectionView alloc] initWithFrame:CGRectMake(0,0,b.size.width,b.size.height-44) collectionViewLayout:layout];
    _grid.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _grid.backgroundColor = [UIColor whiteColor];
    _grid.dataSource = self;
    _grid.delegate = self;
    _grid.alwaysBounceVertical = YES;
    [_grid registerClass:[Tile class] forCellWithReuseIdentifier:@"photo"];
    [_grid registerClass:[UICollectionReusableView class] forSupplementaryViewOfKind:UICollectionElementKindSectionFooter withReuseIdentifier:@"more"];
    _pull = [UIRefreshControl new];
    [_pull addTarget:self action:@selector(refresh) forControlEvents:UIControlEventValueChanged];
    [_grid addSubview:_pull];
    [self.view addSubview:_grid];
    _notice = [UIButton buttonWithType:UIButtonTypeCustom];
    _notice.frame = CGRectMake(8,CGRectGetMidY(_grid.frame)-48,b.size.width-16,96);
    _notice.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleTopMargin | UIViewAutoresizingFlexibleBottomMargin;
    _notice.titleLabel.numberOfLines = 3;
    _notice.titleLabel.font = [UIFont boldSystemFontOfSize:16];
    _notice.titleLabel.textAlignment = NSTextAlignmentCenter;
    [_notice setTitleColor:[UIColor colorWithRed:0.29 green:0.37 blue:0.48 alpha:1] forState:UIControlStateNormal];
    [_notice addTarget:self action:@selector(refresh) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:_notice];

    UIToolbar *bar = [[UIToolbar alloc] initWithFrame:CGRectMake(0,b.size.height-44,b.size.width,44)];
    bar.translucent = NO;
    UIImage *background = DockBarImage();
    if (background) {
        [bar setBackgroundImage:background forToolbarPosition:UIToolbarPositionAny barMetrics:UIBarMetricsDefault];
        bar.tintColor = [UIColor whiteColor];
    }
    bar.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleTopMargin;
    CGFloat stripWidth = b.size.width-90;
    UIView *strip = [[UIView alloc] initWithFrame:CGRectMake(0,0,stripWidth,40)];
    _status = [[UILabel alloc] initWithFrame:strip.bounds];
    _status.backgroundColor = [UIColor clearColor];
    _status.textColor = [UIColor whiteColor];
    _status.shadowColor = [UIColor colorWithWhite:0.1 alpha:0.6];
    _status.shadowOffset = CGSizeMake(0,-1);
    _status.font = [UIFont boldSystemFontOfSize:14];
    _status.adjustsFontSizeToFitWidth = YES;
    _status.minimumScaleFactor = 0.8;
    [strip addSubview:_status];
    _progress = [[UIProgressView alloc] initWithProgressViewStyle:UIProgressViewStyleBar];
    _progress.frame = CGRectMake(0,26,stripWidth-6,10);
    _progress.hidden = YES;
    [strip addSubview:_progress];
    _sync = [[UIBarButtonItem alloc] initWithTitle:@"Sync" style:UIBarButtonItemStyleBordered target:self action:@selector(syncNow)];
    bar.items = @[[[UIBarButtonItem alloc] initWithCustomView:strip],
                  [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemFlexibleSpace target:nil action:nil],_sync];
    [self.view addSubview:bar];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(rollChanged:) name:ALAssetsLibraryChangedNotification object:nil];
}
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    UICollectionViewFlowLayout *layout = (UICollectionViewFlowLayout *)_grid.collectionViewLayout;
    CGFloat side = DockTileSide(_grid.bounds.size.width);
    if (layout.itemSize.width!=side) {
        layout.itemSize = CGSizeMake(side,side);
        [layout invalidateLayout];
    }
}
- (void)openSettings { if (_settings) _settings(); }
- (void)setMessage:(NSString *)message progress:(float)p {
    _status.text = message;
    _status.frame = CGRectMake(0,0,_status.superview.bounds.size.width,p<0 ? 40 : 24);
    _progress.hidden = p<0;
    _progress.progress = MAX(0,p);
    _sync.enabled = !_backup.busy;
}
- (void)syncNow { if (_api && !_backup.busy) [_backup scan]; }
- (void)rollChanged:(NSNotification *)note {
    dispatch_async(dispatch_get_main_queue(), ^{
        if ([UIApplication sharedApplication].applicationState != UIApplicationStateActive) return;
        if (self.automatic) [self.backup scan];
        else [self.backup indexIfAllowed];
    });
}
- (void)setDiskLimitMB:(NSUInteger)megabytes {
    [_thumbnails setDiskLimitMB:megabytes];
    if (!megabytes) { _cacheGeneration++; _rebuildIndex = YES; }
}
- (void)diskUsage:(void (^)(unsigned long long))reply { [_thumbnails diskUsage:reply]; }
- (void)clearCache:(void (^)(void))completion {
    _cacheGeneration++;
    _rebuildIndex = YES;
    [_thumbnails clearDisk:completion];
    if (_offline) [self applyGallery:[Gallery new]];
    else [_grid reloadData];
}
- (void)setAutoUpload:(BOOL)enabled {
    if (enabled==_automatic) return;
    _automatic = enabled;
    if (enabled) [self syncNow];
    else {
        [_backup stop];
        [self setMessage:@"Auto Upload is off" progress:-1];
    }
}
- (NSDictionary *)backupHistory { return _backup.history; }
- (void)disconnect { [self closeClearingDisk:YES]; }
- (void)closeClearingDisk:(BOOL)clear {
    [_retry invalidate];
    _retry = nil;
    [_backup stop];
    _backup = nil;
    [_search cancel];
    _search = nil;
    [_thumbnails stopClearingDisk:clear];
    _thumbnails = nil;
    _api = nil;
    _cacheGeneration++;
    _offline = _live = NO;
    self.title = @"PhotoDock";
    [_pull endRefreshing];
    _automatic = _reloadOnReturn = _failedPage = NO;
    _gallery = [Gallery new];
    [_grid reloadData];
}
- (void)connect:(FerryAPI *)api automatic:(BOOL)automatic ledger:(NSString *)ledger {
    [self loadViewIfNeededCompat];
    [self closeClearingDisk:![_api.key isEqual:api.key] || ![_api.root isEqual:api.root]];
    _api = api;
    _automatic = automatic;
    _backup = [[Backup alloc] initWithAPI:api ledger:ledger];
    __weak Photos *weak = self;
    NSString *directory = [NSHomeDirectory() stringByAppendingPathComponent:@"Library/Caches/local.photoferry.legacy/tiles-v1"];
    _thumbnails = [[Thumbnails alloc] initWithAPI:api directory:[directory stringByAppendingPathComponent:ledger.lastPathComponent]];
    NSUInteger generation = _cacheGeneration;
    [_thumbnails restoreGallery:^(Gallery *gallery) {
        Photos *view = weak;
        if (!view || view.cacheGeneration!=generation || view.live || !gallery.ids.count) return;
        [view.thumbnails setOffline:YES];
        [view applyGallery:gallery];
    }];
    _thumbnails.loaded = ^(NSString *uid,NSData *pixels) {
        for (Tile *tile in weak.grid.visibleCells) {
            if ([tile.identifier isEqual:uid]) [tile display:pixels];
        }
    };
    _backup.changed = ^(NSString *msg,float p) { [weak setMessage:msg progress:p]; };
    _backup.createdPhoto = ^(NSString *uid,NSData *pixels) { [weak.thumbnails rememberUpload:uid pixels:pixels]; };
    _backup.uploaded = ^{
        Photos *view = weak;
        if (!view.presentedViewController && view.view.window) [view refresh];
        else view.reloadOnReturn = YES;
    };
    [self setMessage:automatic ? @"Checking Camera Roll…" : @"Auto Upload is off" progress:-1];
    _retry = [NSTimer scheduledTimerWithTimeInterval:90 target:self selector:@selector(retryIfNeeded:) userInfo:nil repeats:YES];
    [self refresh];
    if (automatic) [self syncNow];
    else [_backup indexIfAllowed];
}
// Accessing view loads UIKit's hierarchy on iOS 6, before the controller is presented.
- (void)loadViewIfNeededCompat { (void)self.view; }
- (void)retryIfNeeded:(NSTimer *)timer {
    if ([UIApplication sharedApplication].applicationState != UIApplicationStateActive || self.presentedViewController) return;
    if (_automatic && !_backup.busy && [ALAssetsLibrary authorizationStatus]==ALAuthorizationStatusAuthorized) [self syncNow];
    if (_offline || (_failedPage && !_gallery.ids.count)) [self refresh];
}
- (void)resume {
    if (!_api) return;
    if (_automatic) [_backup scan];
    else [_backup indexIfAllowed];
    if (!self.presentedViewController && (_failedPage || !_gallery.ids.count || _reloadOnReturn)) [self refresh];
}
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    if (_reloadOnReturn) [self refresh];
    if (_rebuildIndex && _live && !_offline) {
        [_thumbnails storeGallery:_gallery];
        _rebuildIndex = NO;
    }
    [self scheduleTiles];
}
- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    [_thumbnails show:@[] ahead:@[]];
}
- (void)didReceiveMemoryWarning {
    [super didReceiveMemoryWarning];
    [_thumbnails releaseMemory];
}
- (void)refresh { [self fetch:nil]; }
- (void)more { if (_gallery.next && !_search) [self fetch:_gallery.next]; }
- (void)applyGallery:(Gallery *)gallery {
    Gallery *old = _gallery;
    NSDictionary *changes = [gallery changesFrom:old];
    NSMutableArray *remove = [NSMutableArray array], *insert = [NSMutableArray array];
    for (NSString *name in @[@"remove",@"insert"]) {
        [changes[name] enumerateIndexesUsingBlock:^(NSUInteger i,BOOL *stop) {
            [( [name isEqual:@"remove"] ? remove : insert ) addObject:[NSIndexPath indexPathForItem:i inSection:0]];
        }];
    }
    if (changes && !remove.count && old.ids.count) {
        NSMutableDictionary *changed = [NSMutableDictionary dictionary];
        for (NSString *uid in gallery.ids)
            if (![old.versions[uid] isEqual:gallery.versions[uid]]) changed[uid] = gallery.versions[uid];
        [_thumbnails updateVersions:changed replacing:NO];
    } else [_thumbnails updateVersions:gallery.versions replacing:YES];
    BOOL animate = _grid.window && old.ids.count && changes && insert.count+remove.count<=80;
    CGPoint offset = _grid.contentOffset;
    if (animate && (remove.count || insert.count)) {
        [_grid layoutIfNeeded];
        [_grid performBatchUpdates:^{
            self.gallery = gallery;
            if (remove.count) [self.grid deleteItemsAtIndexPaths:remove];
            if (insert.count) [self.grid insertItemsAtIndexPaths:insert];
        } completion:^(BOOL finished){ [self scheduleTiles]; }];
    } else {
        _gallery = gallery;
        if (!animate) [_grid reloadData];
    }
    // Keep the same rows in view when an upload finishes while browsing older photos.
    if (animate && !remove.count && insert.count && offset.y>40 && [(NSIndexPath *)insert.lastObject item]<(NSInteger)insert.count) {
        offset.y += DockInsertedHeight(insert.count,_grid.bounds.size.width);
        _grid.contentOffset = offset;
    }
    for (Tile *tile in _grid.visibleCells) {
        NSString *uid = tile.identifier;
        if (!uid || [old.versions[uid] isEqual:gallery.versions[uid]]) continue;
        [tile display:[_thumbnails cached:uid]];
    }
    _notice.hidden = gallery.ids.count>0;
    [self scheduleTiles];
}
- (void)fetch:(id)token {
    if (!_api) return;
    [_search cancel];
    _reloadOnReturn = NO;
    _failedPage = NO;
    if (!_gallery.ids.count) {
        [_notice setTitle:@"Loading photos…" forState:UIControlStateNormal];
        _notice.hidden = NO;
    }
    _footer.enabled = NO;
    [_footer setTitle:@"Loading…" forState:UIControlStateNormal];
    __weak Photos *weak = self;
    _search = [_api page:token reply:^(NSDictionary *page, NSString *problem){
        Photos *view = weak;
        if (!view) return;
        view.search = nil;
        [view.pull endRefreshing];
        view.failedPage = problem!=nil;
        view.footer.enabled = problem!=nil;
        [view.footer setTitle:problem ? @"Tap to retry" : @"Loading…" forState:UIControlStateNormal];
        if (!problem) {
            [view.thumbnails setOffline:NO];
            Gallery *gallery = [view.gallery merging:page append:token!=nil preserveTail:view.live];
            view.live = YES;
            view.offline = NO;
            view.title = @"PhotoDock";
            if (token && ([token isEqual:gallery.next] || gallery.ids.count==view.gallery.ids.count)) {
                view.failedPage = YES; // Never auto-loop a repeated cursor.
                view.footer.enabled = YES;
                [view.footer setTitle:@"Tap to retry" forState:UIControlStateNormal];
            }
            [view applyGallery:gallery];
            [view.thumbnails storeGallery:gallery];
            view.rebuildIndex = NO;
        } else if (!token) {
            view.offline = YES;
            [view.thumbnails setOffline:YES];
            view.title = @"Offline";
            if (view.gallery.ids.count) [view setMessage:problem progress:-1];
            [view scheduleTiles];
        }
        view.notice.hidden = view.gallery.ids.count>0;
        [view.notice setTitle:problem ? [problem stringByAppendingString:@"\nTap to retry"] : @"No photos on Immich yet.\nTap to refresh." forState:UIControlStateNormal];
    }];
}
- (NSInteger)collectionView:(UICollectionView *)view numberOfItemsInSection:(NSInteger)section { return _gallery.ids.count; }
- (UICollectionViewCell *)collectionView:(UICollectionView *)view cellForItemAtIndexPath:(NSIndexPath *)index {
    Tile *tile = [view dequeueReusableCellWithReuseIdentifier:@"photo" forIndexPath:index];
    NSString *uid = _gallery.ids[index.item];
    tile.accessibilityLabel = [NSString stringWithFormat:@"Photo %ld",(long)index.item+1];
    tile.identifier = uid;
    NSData *pixels = [_thumbnails cached:uid];
    if (pixels) [tile display:pixels];
    else tile.error.hidden = YES;
    [self scheduleTiles];
    return tile;
}
- (void)collectionView:(UICollectionView *)view didEndDisplayingCell:(UICollectionViewCell *)cell forItemAtIndexPath:(NSIndexPath *)path {
    [self scheduleTiles];
}
- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    [self scheduleTiles];
}
// Let UICollectionView finish recycling cells before deciding which transfers to
// keep. A row crossing the viewport produces one update, not four separate ones.
- (void)scheduleTiles {
    if (_tilesScheduled || !_thumbnails) return;
    _tilesScheduled = YES;
    dispatch_async(dispatch_get_main_queue(), ^{
        self.tilesScheduled = NO;
        if (!self.grid.window || !self.thumbnails) return;
        NSArray *paths = [self.grid.indexPathsForVisibleItems sortedArrayUsingSelector:@selector(compare:)];
        NSMutableArray *visible = [NSMutableArray array];
        NSInteger first = NSIntegerMax, last = -1;
        for (NSIndexPath *path in paths) {
            if (path.item<0 || (NSUInteger)path.item>=self.gallery.ids.count) continue;
            first = MIN(first,path.item);
            last = MAX(last,path.item);
            [visible addObject:self.gallery.ids[path.item]];
        }
        NSMutableArray *ahead = [NSMutableArray array];
        NSUInteger batch = 2*DockColumns(self.grid.bounds.size.width);
        if (last>=0) {
            NSInteger direction = first < self.firstRow ? -1 : 1;
            self.firstRow = first;
            NSInteger i = direction>0 ? last+1 : first-1;
            for (; i>=0 && (NSUInteger)i<self.gallery.ids.count && ahead.count<batch; i+=direction)
                [ahead addObject:self.gallery.ids[i]];
        }
        [self.thumbnails show:visible ahead:ahead];
        if (last>=0 && (NSUInteger)last+batch+1>=self.gallery.ids.count && !self.failedPage && !self.offline)
            [self more];
    });
}
- (void)collectionView:(UICollectionView *)v didSelectItemAtIndexPath:(NSIndexPath *)index {
    if (self.presentedViewController || (NSUInteger)index.item>=_gallery.ids.count) return;
    Picture *picture = [[Picture alloc] initWithAPI:_api items:_gallery.ids index:index.item];
    picture.local = _backup.local;
    picture.details = _gallery.details;
    picture.offline = _offline || !_live;
    picture.offlineTiles = _thumbnails;
    __weak Photos *weak = self;
    picture.thumbnail = ^UIImage *(NSString *uid) {
        CGImageRef image = DockCreateThumbnail([weak.thumbnails cached:uid]);
        if (!image) return nil;
        UIImage *tile = [UIImage imageWithCGImage:image scale:2 orientation:UIImageOrientationUp];
        CGImageRelease(image);
        return tile;
    };
    picture.returnToPhoto = ^(NSString *uid) {
        Photos *grid = weak;
        NSUInteger position = [grid.gallery.ids indexOfObject:uid];
        if (position == NSNotFound || grid.reloadOnReturn) return;
        NSIndexPath *path = [NSIndexPath indexPathForItem:position inSection:0];
        if (![grid.grid.indexPathsForVisibleItems containsObject:path])
            [grid.grid scrollToItemAtIndexPath:path atScrollPosition:UICollectionViewScrollPositionCenteredVertically animated:NO];
    };
    [self presentViewController:picture animated:YES completion:nil];
}
- (CGSize)collectionView:(UICollectionView *)v layout:(UICollectionViewLayout *)layout referenceSizeForFooterInSection:(NSInteger)s {
    return _gallery.next ? CGSizeMake(v.bounds.size.width,52) : CGSizeZero;
}
- (UICollectionReusableView *)collectionView:(UICollectionView *)v viewForSupplementaryElementOfKind:(NSString *)kind atIndexPath:(NSIndexPath *)index {
    UICollectionReusableView *footer = [v dequeueReusableSupplementaryViewOfKind:kind withReuseIdentifier:@"more" forIndexPath:index];
    UIButton *button = (UIButton *)[footer viewWithTag:701];
    if (!button) {
        button = [UIButton buttonWithType:UIButtonTypeCustom];
        [button setTitleColor:[UIColor darkGrayColor] forState:UIControlStateNormal];
        button.tag = 701;
        button.frame = CGRectMake(6,2,v.bounds.size.width-12,42);
        button.autoresizingMask = UIViewAutoresizingFlexibleWidth;
        [button addTarget:self action:@selector(more) forControlEvents:UIControlEventTouchUpInside];
        [footer addSubview:button];
    }
    _footer = button;
    button.enabled = _failedPage;
    [button setTitle:_failedPage ? @"Tap to retry" : @"Loading…" forState:UIControlStateNormal];
    return footer;
}
@end
