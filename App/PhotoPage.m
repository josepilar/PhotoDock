#import "PhotoPage.h"
#import "Preview.h"
#import "LocalPhotos.h"
#import "Thumbnails.h"

@interface PhotoPage () <UIScrollViewDelegate>
@property(nonatomic, strong) UIScrollView *scroll;
@property(nonatomic, strong) UIImageView *photo;
@property(nonatomic, strong) UIActivityIndicatorView *spinner;
@property(nonatomic, strong) UIButton *retry;
@property(nonatomic, strong) FerryTransfer *transfer;
@property(nonatomic) BOOL loading;
@end

@implementation PhotoPage
- (instancetype)initWithThumbnail:(UIImage *)tile {
    if (!(self = [super initWithFrame:CGRectZero])) return nil;
    _scroll = [[UIScrollView alloc] initWithFrame:CGRectZero];
    _scroll.showsHorizontalScrollIndicator = _scroll.showsVerticalScrollIndicator = NO;
    _scroll.delegate = self;
    [self addSubview:_scroll];
    _photo = [[UIImageView alloc] initWithImage:tile];
    _photo.contentMode = UIViewContentModeScaleAspectFit;
    [_scroll addSubview:_photo];
    _spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleWhiteLarge];
    [self addSubview:_spinner];
    _retry = [UIButton buttonWithType:UIButtonTypeCustom];
    [_retry addTarget:self action:@selector(retryPhoto) forControlEvents:UIControlEventTouchUpInside];
    _retry.titleLabel.font = [UIFont boldSystemFontOfSize:14];
    _retry.titleLabel.numberOfLines = 2;
    _retry.titleLabel.textAlignment = NSTextAlignmentCenter;
    _retry.hidden = YES;
    [self addSubview:_retry];
    return self;
}
- (void)dealloc {
    _scroll.delegate = nil;
    [_transfer cancel];
}
- (BOOL)failed { return !_retry.hidden; }
- (BOOL)zoomed { return _scroll.zoomScale>1.001; }
- (void)retryPhoto {
    _retry.hidden = YES;
    [_delegate pageDidLoad:self];
}
- (void)centerPhoto {
    CGSize s = _scroll.bounds.size, p = _photo.frame.size;
    _photo.center = CGPointMake(MAX(s.width,p.width)/2,MAX(s.height,p.height)/2);
}
- (void)fit {
    [_scroll setZoomScale:1 animated:NO];
    CGSize size = _photo.image ? DockFitSize(_photo.image.size,_scroll.bounds.size) : CGSizeZero;
    _photo.frame = (CGRect){CGPointZero,size};
    _scroll.contentSize = size;
    _scroll.contentOffset = CGPointZero;
    [self centerPhoto];
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect b = self.bounds;
    if (!CGSizeEqualToSize(b.size,_scroll.bounds.size)) {
        _scroll.frame = b;
        [self fit];
        [_delegate pageDidZoom:self];
    }
    _spinner.center = CGPointMake(CGRectGetMidX(b),CGRectGetMidY(b));
    _retry.frame = CGRectMake(0,CGRectGetMidY(b)-40,b.size.width,80);
}
- (UIView *)viewForZoomingInScrollView:(UIScrollView *)scroll { return _photo; }
- (void)scrollViewDidZoom:(UIScrollView *)scroll {
    [self centerPhoto];
    [_delegate pageDidZoom:self];
}
- (void)scrollViewDidEndZooming:(UIScrollView *)scroll withView:(UIView *)view atScale:(float)scale {
    [_delegate pageDidZoom:self];
}
- (void)resetZoom { [_scroll setZoomScale:1 animated:NO]; }
- (void)toggleZoomAt:(CGPoint)point {
    if (!_preview || _scroll.zooming) return;
    if (self.zoomed) [_scroll setZoomScale:1 animated:YES];
    else [_scroll zoomToRect:DockZoomRect(_photo.bounds.size,_scroll.bounds.size,
                                          [_photo convertPoint:point fromView:self]) animated:YES];
}
- (void)display:(UIImage *)image problem:(NSString *)problem {
    _loading = NO;
    [_spinner stopAnimating];
    _preview = image;
    _photo.image = image;
    if (image) {
        _scroll.maximumZoomScale = 4;
        [self fit];
    } else {
        [_retry setTitle:[(problem ?: @"Preview unavailable.") stringByAppendingString:@"\nTap to retry"]
                forState:UIControlStateNormal];
        _retry.hidden = NO;
    }
    [_delegate pageDidLoad:self];
}
- (void)load:(NSString *)identifier from:(FerryAPI *)api local:(LocalPhotos *)local metadata:(NSDictionary *)metadata {
    if (_loading || _preview || self.failed) return;
    _loading = YES;
    // Check the session before showing a spinner, reading the Camera Roll or
    // asking Immich. A decoded hit is ready in the same frame.
    UIImage *image = [_recentImages objectForKey:identifier];
    if (image) { [self display:image problem:nil]; return; }
    DockPreviewCache *cache = _previewData;
    if (!cache) { [self loadUncached:identifier from:api local:local metadata:metadata]; return; }
    __weak PhotoPage *weak = self;
    [cache readDataForKey:identifier reply:^(NSData *bytes) {
        if (bytes) [weak decode:bytes identifier:nil];
        else [weak loadUncached:identifier from:api local:local metadata:metadata];
    }];
}
- (void)loadUncached:(NSString *)identifier from:(FerryAPI *)api local:(LocalPhotos *)local metadata:(NSDictionary *)metadata {
    [_spinner startAnimating];
    __weak PhotoPage *weak = self;
    if (local && metadata) {
        [local load:metadata reply:^(UIImage *image) {
            if (image) [weak display:image problem:nil];
            else [weak request:identifier from:api];
        }];
    } else [self request:identifier from:api];
}
- (void)request:(NSString *)identifier from:(FerryAPI *)api {
    if (!api) {
        if (!_offlineTiles) { [self display:nil problem:@"Connect to home Wi-Fi."]; return; }
        __weak PhotoPage *weak = self;
        [_offlineTiles readTile:identifier reply:^(NSData *pixels) {
            PhotoPage *page = weak;
            if (!page) return;
            CGImageRef cg = DockCreateThumbnail(pixels);
            UIImage *image = cg ? [UIImage imageWithCGImage:cg] : page.photo.image;
            if (cg) CGImageRelease(cg);
            page->_thumbnailOnly = image!=nil;
            [page display:image problem:@"Connect to home Wi-Fi."];
        }];
        return;
    }
    __weak PhotoPage *weak = self;
    _transfer = [api photo:identifier preview:YES reply:^(NSData *data, NSString *problem) {
        PhotoPage *page = weak;
        if (!page) return;
        page.transfer = nil;
        if (!data) {
            if (page.offlineTiles && [problem isEqual:@"Waiting for home Wi-Fi."])
                [page request:identifier from:nil];
            else [page display:nil problem:problem];
            return;
        }
        [page decode:data identifier:identifier];
    }];
}
- (void)decode:(NSData *)data identifier:(NSString *)identifier {
    static dispatch_queue_t decoding;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ decoding = dispatch_queue_create("local.photoferry.decode",DISPATCH_QUEUE_SERIAL); });
    __weak PhotoPage *weak = self;
    dispatch_async(decoding, ^{
        @autoreleasepool {
            if (!weak) return;
            CGImageRef cg = DockCreatePreview(data);
            UIImage *image = cg ? [UIImage imageWithCGImage:cg] : nil;
            if (cg) CGImageRelease(cg);
            dispatch_async(dispatch_get_main_queue(), ^{
                PhotoPage *page = weak;
                if (!page) return;
                // A cached response already has a home. Keep just one compressed copy.
                if (image && identifier) [page.previewData setObject:data forKey:identifier cost:data.length];
                [page display:image problem:nil];
            });
        }
    });
}
@end
