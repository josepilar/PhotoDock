#import "Picture.h"
#import "Device.h"
#import "PhotoPage.h"
#import "Preview.h"
#import "Details.h"

// Available from iOS 7. Declare the public selector for the 6.1 SDK.
@interface UIViewController (DockScrollInsets)
- (void)setAutomaticallyAdjustsScrollViewInsets:(BOOL)enabled;
@end

static const CGFloat PageGap = 20;

@interface Picture () <UIScrollViewDelegate, UINavigationBarDelegate, UIGestureRecognizerDelegate, PhotoPageDelegate>
@property(nonatomic, strong) FerryAPI *api;
@property(nonatomic, copy) NSArray *items;
@property(nonatomic) NSUInteger index;
@property(nonatomic) NSInteger direction;
@property(nonatomic) NSTimeInterval conserveUntil;
@property(nonatomic, strong) UIScrollView *pager;
@property(nonatomic, strong) NSMutableDictionary *pages;
@property(nonatomic, strong) DockPreviewCache *recentImages, *previewData;
@property(nonatomic, strong) UINavigationBar *top;
@property(nonatomic, strong) UIToolbar *bottom;
@property(nonatomic, strong) UIBarButtonItem *share, *previous, *next, *play, *pause;
@property(nonatomic) UIStatusBarStyle priorStyle;
@property(nonatomic) BOOL priorHidden, barsHidden, visible, playing, moving, closing;
@end

@implementation Picture
- (instancetype)initWithAPI:(FerryAPI *)api items:(NSArray *)items index:(NSUInteger)index {
    if (!(self = [super init])) return nil;
    _api = api;
    _items = [items copy];
    _index = index;
    _direction = 1;
    _pages = [NSMutableDictionary dictionary];
    self.wantsFullScreenLayout = YES;
    self.modalPresentationStyle = UIModalPresentationFullScreen;
    self.modalTransitionStyle = UIModalTransitionStyleCrossDissolve;
    return self;
}
- (NSUInteger)supportedInterfaceOrientations { return UIInterfaceOrientationMaskAllButUpsideDown; }
- (PhotoPage *)current { return _pages[@(_index)]; }

- (UIBarButtonItem *)button:(UIBarButtonSystemItem)kind action:(SEL)action label:(NSString *)label {
    UIBarButtonItem *button = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:kind target:self action:action];
    button.accessibilityLabel = label;
    return button;
}
- (UIBarButtonItem *)space {
    return [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemFlexibleSpace target:nil action:NULL];
}
- (void)updateToolbar {
    _bottom.items = @[_share,[self space],_previous,[self space],_playing ? _pause : _play,[self space],_next];
}
- (void)viewDidLoad {
    [super viewDidLoad];
    if ([self respondsToSelector:@selector(setAutomaticallyAdjustsScrollViewInsets:)])
        [self setAutomaticallyAdjustsScrollViewInsets:NO];
    self.view.backgroundColor = [UIColor blackColor];
    _pager = [[UIScrollView alloc] initWithFrame:CGRectZero];
    _pager.pagingEnabled = YES;
    _pager.showsHorizontalScrollIndicator = _pager.showsVerticalScrollIndicator = NO;
    _pager.panGestureRecognizer.maximumNumberOfTouches = 1;
    _pager.delegate = self;
    [self.view addSubview:_pager];

    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(toggleControls)];
    UITapGestureRecognizer *doubleTap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(zoom:)];
    tap.delegate = doubleTap.delegate = self;
    doubleTap.numberOfTapsRequired = 2;
    [tap requireGestureRecognizerToFail:doubleTap];
    [_pager addGestureRecognizer:tap];
    [_pager addGestureRecognizer:doubleTap];

    // Use iOS 6's own translucent black chrome and native, arrow-shaped back button.
    _top = [[UINavigationBar alloc] initWithFrame:CGRectZero];
    _top.barStyle = UIBarStyleBlack;
    _top.translucent = YES;
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"Info" style:UIBarButtonItemStyleBordered target:self action:@selector(showInfo)];
    _top.items = @[[[UINavigationItem alloc] initWithTitle:@"Photos"],self.navigationItem];
    _top.delegate = self;
    [self.view addSubview:_top];
    _bottom = [[UIToolbar alloc] initWithFrame:CGRectZero];
    _bottom.barStyle = UIBarStyleBlack;
    _bottom.translucent = YES;
    _share = [self button:UIBarButtonSystemItemAction action:@selector(sharePreview) label:@"Share preview"];
    _previous = [self button:UIBarButtonSystemItemRewind action:@selector(previousPhoto) label:@"Previous photo"];
    _next = [self button:UIBarButtonSystemItemFastForward action:@selector(nextPhoto) label:@"Next photo"];
    _play = [self button:UIBarButtonSystemItemPlay action:@selector(playSlides) label:@"Play slideshow"];
    _pause = [self button:UIBarButtonSystemItemPause action:@selector(toggleControls) label:@"Pause slideshow"];
    [self updateToolbar];
    [self.view addSubview:_bottom];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(inactive:)
        name:UIApplicationWillResignActiveNotification object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(active:)
        name:UIApplicationDidBecomeActiveNotification object:nil];
}
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGSize size = self.view.bounds.size;
    CGFloat height = size.width>size.height ? 32 : 44;
    // Keep all three overlays in fixed positions even during a status bar fade.
    _top.frame = CGRectMake(0,20,size.width,height);
    _bottom.frame = CGRectMake(0,size.height-height,size.width,height);
    if (CGSizeEqualToSize(_pager.bounds.size,CGSizeMake(size.width+PageGap,size.height))) return;
    CGFloat stride = size.width+PageGap;
    _pager.frame = CGRectMake(-PageGap/2,0,stride,size.height);
    _pager.contentSize = CGSizeMake(stride*_items.count,size.height);
    [_pager setContentOffset:CGPointMake(stride*_index,0) animated:NO];
    [self settle];
}
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    UIApplication *app = [UIApplication sharedApplication];
    if (!_visible) {
        _priorStyle = app.statusBarStyle;
        _priorHidden = app.statusBarHidden;
    }
    _visible = YES;
    app.statusBarStyle = UIStatusBarStyleBlackTranslucent;
    app.statusBarHidden = _barsHidden;
}
- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    [self scheduleFade];
}
- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [self stopSlides];
    [self cancelFade];
    _visible = NO;
    UIApplication *app = [UIApplication sharedApplication];
    app.statusBarStyle = _priorStyle;
    app.statusBarHidden = _priorHidden;
}
- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    // Info and Share can cover the viewer without ending its session.
    if (!_closing && !self.isBeingDismissed) return;
    _closing = YES;
    [self clearPreviews];
    for (PhotoPage *page in _pages.allValues) [page removeFromSuperview];
    [_pages removeAllObjects];
}
- (void)clearPreviews {
    // Pages have weak references. Late callbacks cannot repopulate a purged cache.
    _recentImages = nil;
    _previewData = nil;
}
- (void)dealloc {
    _top.delegate = nil;
    _pager.delegate = nil;
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

#pragma mark - Overlays

- (void)cancelFade { [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(fade) object:nil]; }
- (void)scheduleFade {
    [self cancelFade];
    if (_visible && !_barsHidden && !_moving && self.current.preview && !self.presentedViewController && !UIAccessibilityIsVoiceOverRunning())
        [self performSelector:@selector(fade) withObject:nil afterDelay:3.0];
}
- (void)setControlsHidden:(BOOL)hidden {
    [self cancelFade];
    if (!_visible || _closing) return;
    if (_barsHidden!=hidden) {
        _barsHidden = hidden;
        [[UIApplication sharedApplication] setStatusBarHidden:hidden withAnimation:UIStatusBarAnimationFade];
        _top.userInteractionEnabled = _bottom.userInteractionEnabled = !hidden;
        [UIView animateWithDuration:0.25 delay:0
                            options:UIViewAnimationOptionBeginFromCurrentState|UIViewAnimationOptionAllowUserInteraction
                         animations:^{ self.top.alpha = self.bottom.alpha = hidden ? 0 : 1; } completion:nil];
    }
    if (!hidden) [self scheduleFade];
}
- (void)fade { [self setControlsHidden:YES]; }
- (void)toggleControls {
    BOOL reveal = _barsHidden || _playing;
    [self stopSlides];
    [self setControlsHidden:!reveal];
}
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gesture shouldReceiveTouch:(UITouch *)touch {
    for (UIView *v=touch.view; v && v!=_pager; v=v.superview)
        if ([v isKindOfClass:[UIControl class]]) return NO;
    return YES;
}
- (void)zoom:(UITapGestureRecognizer *)gesture {
    if (_moving || !self.current.preview) return;
    [self stopSlides];
    [self.current toggleZoomAt:[gesture locationInView:self.current]];
}
- (void)pageDidZoom:(PhotoPage *)page {
    if (page!=self.current) return;
    _pager.scrollEnabled = !page.zoomed;
    if (page.zoomed && !_barsHidden && !UIAccessibilityIsVoiceOverRunning()) [self fade];
}
- (BOOL)navigationBar:(UINavigationBar *)bar shouldPopItem:(UINavigationItem *)item {
    [self closeViewer];
    return NO;
}
- (BOOL)accessibilityPerformEscape { [self closeViewer]; return YES; }
- (void)closeViewer {
    if (_closing) return;
    _closing = YES;
    [self clearPreviews];
    [self stopSlides];
    [self cancelFade];
    if (_returnToPhoto) _returnToPhoto(_items[_index]);
    [self dismissViewControllerAnimated:YES completion:nil];
}

#pragma mark - Paging

- (void)updateButtons {
    self.navigationItem.rightBarButtonItem.enabled = !_moving;
    _share.enabled = !_moving && self.current.preview!=nil && !self.current.thumbnailOnly;
    _play.enabled = !_moving && self.current.preview && _items.count>1;
    _previous.enabled = !_moving && _index>0;
    _next.enabled = !_moving && _index+1<_items.count;
}
- (void)settle {
    if (_closing) return;
    CGFloat stride = _pager.bounds.size.width;
    _moving = NO;
    NSUInteger next = DockNearestPage(_pager.contentOffset.x,stride,_items.count);
    if (next!=_index) _direction = next>_index ? 1 : -1;
    _index = next;
    self.navigationItem.title = [NSString stringWithFormat:@"%lu of %lu",(unsigned long)_index+1,(unsigned long)_items.count];

    // Each page owns its request. Dropping it cancels the transfer, and a late
    // decode can only update that same page, never a recycled view.
    NSUInteger first = _index ? _index-1 : 0, last = MIN(_items.count-1,_index+1);
    // Compact devices keep thumbnail placeholders for swiping but release the
    // old full-size page (including its transfer) as soon as the swipe settles.
    BOOL compact = DockLowMemory() || _conserveUntil>[NSDate timeIntervalSinceReferenceDate];
    for (NSNumber *key in _pages.allKeys) {
        NSUInteger i = key.unsignedIntegerValue;
        if (i==_index || (!compact && i>=first && i<=last)) continue;
        [_pages[key] removeFromSuperview];
        [_pages removeObjectForKey:key];
    }
    for (NSUInteger i=first; i<=last; ++i) {
        PhotoPage *page = _pages[@(i)];
        if (!page) {
            page = [[PhotoPage alloc] initWithThumbnail:_thumbnail ? _thumbnail(_items[i]) : nil];
            page.delegate = self;
            _pages[@(i)] = page;
            [_pager addSubview:page];
        }
        page.frame = CGRectMake(i*stride+PageGap/2,0,stride-PageGap,_pager.bounds.size.height);
        if (i!=_index) [page resetZoom];
    }
    _pager.scrollEnabled = !self.current.zoomed;
    [self pageDidLoad:self.current];
}
- (void)loadAt:(NSUInteger)index {
    PhotoPage *page = _pages[@(index)];
    if (!page) return;
    NSString *uid = _items[index];
    if (!_recentImages && _conserveUntil<=[NSDate timeIntervalSinceReferenceDate]) {
        BOOL compact = DockLowMemory();
        _recentImages = [[DockPreviewCache alloc] initWithByteLimit:(compact ? 8 : 24)*1024*1024];
        _previewData = [[DockPreviewCache alloc] initWithByteLimit:(compact ? 2 : 8)*1024*1024];
    }
    page.recentImages = _recentImages;
    page.previewData = _previewData;
    page.offlineTiles = _offlineTiles;
    [page load:uid from:_offline ? nil : _api local:_local metadata:_details[uid]];
}
- (void)preload {
    if (_moving || _closing || DockLowMemory() || _conserveUntil>[NSDate timeIntervalSinceReferenceDate]) return;
    NSInteger first = (NSInteger)_index+_direction;
    PhotoPage *ahead = _pages[@(first)];
    if (ahead && !ahead.preview && !ahead.failed) [self loadAt:first];
    else [self loadAt:(NSInteger)_index-_direction];
}
- (void)pageDidLoad:(PhotoPage *)page {
    if (_closing) return;
    if (page!=self.current) {
        if (self.current.preview) [self preload];
        return;
    }
    [self updateButtons];
    if (page.failed) {
        [self stopSlides];
        [self setControlsHidden:NO];
    } else if (!page.preview) {
        [self loadAt:_index];
        return;
    } else {
        // Reserve decoded space for photos actually viewed, including local
        // matches. A thumbnail fallback must never masquerade as a preview.
        if (!page.thumbnailOnly && _recentImages) {
            CGImageRef cg = page.preview.CGImage;
            if (cg) [_recentImages setObject:page.preview forKey:_items[_index]
                                         cost:CGImageGetBytesPerRow(cg)*CGImageGetHeight(cg)];
        }
        [self scheduleFade];
        if (_playing) [self scheduleSlide];
    }
    // Wait until the selected photo has finished before spending bandwidth on neighbors.
    [self preload];
}
- (void)beginMove {
    [self cancelFade];
    _moving = YES;
    [self updateButtons];
}
- (void)scrollViewWillBeginDragging:(UIScrollView *)scroll {
    [self stopSlides];
    [self beginMove];
}
- (void)scrollViewDidEndDragging:(UIScrollView *)scroll willDecelerate:(BOOL)decelerate {
    if (!decelerate) [self settle];
}
- (void)scrollViewDidEndDecelerating:(UIScrollView *)scroll { [self settle]; }
- (void)scrollViewDidEndScrollingAnimation:(UIScrollView *)scroll { [self settle]; }
- (void)goTo:(NSUInteger)index {
    if (_moving || index==_index || index>=_items.count) return;
    [self.current resetZoom];
    [self beginMove];
    [_pager setContentOffset:CGPointMake(index*_pager.bounds.size.width,0) animated:YES];
}
- (void)previousPhoto { [self stopSlides]; if (_index) [self goTo:_index-1]; }
- (void)nextPhoto { [self stopSlides]; [self goTo:_index+1]; }
- (void)didReceiveMemoryWarning {
    [super didReceiveMemoryWarning];
    [self clearPreviews];
    _conserveUntil = [NSDate timeIntervalSinceReferenceDate]+60;
    for (NSNumber *key in _pages.allKeys) {
        if (key.unsignedIntegerValue==_index) continue;
        [_pages[key] removeFromSuperview];
        [_pages removeObjectForKey:key];
    }
}

#pragma mark - Photo actions

- (void)showInfo {
    if (_moving || self.presentedViewController) return;
    [self stopSlides];
    [self cancelFade];
    Details *info = [Details photo:_details[_items[_index]]];
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:info];
    nav.navigationBar.barStyle = UIBarStyleBlack;
    [self presentViewController:nav animated:YES completion:nil];
}

- (void)sharePreview {
    UIImage *image = self.current.preview;
    if (!image || self.presentedViewController) return;
    [self stopSlides];
    [self cancelFade];
    UIActivityViewController *actions = [[UIActivityViewController alloc] initWithActivityItems:@[image] applicationActivities:nil];
    // Saving this resized preview to Camera Roll would queue a duplicate backup.
    actions.excludedActivityTypes = @[UIActivityTypeSaveToCameraRoll];
    __weak Picture *weak = self;
    actions.completionHandler = ^(NSString *type,BOOL completed) { [weak scheduleFade]; };
    [self presentViewController:actions animated:YES completion:nil];
}
- (void)stopSlides {
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(advanceSlide) object:nil];
    if (!_playing) return;
    _playing = NO;
    [self updateToolbar];
}
- (void)inactive:(NSNotification *)note {
    [self stopSlides];
    [self cancelFade];
}
- (void)active:(NSNotification *)note { [self scheduleFade]; }
- (void)playSlides {
    if (_moving || !self.current.preview || _items.count<2) return;
    [self.current resetZoom];
    _playing = YES;
    [self updateToolbar];
    [self fade];
    if (_index+1==_items.count) {
        [_pager setContentOffset:CGPointZero animated:NO];
        [self settle];
    } else [self scheduleSlide];
}
- (void)scheduleSlide {
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(advanceSlide) object:nil];
    [self performSelector:@selector(advanceSlide) withObject:nil afterDelay:5.0];
}
- (void)advanceSlide {
    if (!_visible || !_playing) return;
    if (_index+1<_items.count) [self goTo:_index+1];
    else { [self stopSlides]; [self setControlsHidden:NO]; }
}
@end
