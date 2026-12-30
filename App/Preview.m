#import "Preview.h"
#import "Device.h"
#import <ImageIO/ImageIO.h>
#import <webp/decode.h>

static void releasePixels(void *info, const void *data, size_t size) {
    free((void *)data);
}

CGImageRef DockCreatePreview(NSData *data) {
    if (!data.length) return NULL;
    const int maxSide = DockLowMemory() ? 960 : 1440;
    WebPDecoderConfig config;
    if (!WebPInitDecoderConfig(&config)) return NULL;
    if (WebPGetFeatures(data.bytes,data.length,&config.input)==VP8_STATUS_OK) {
        int w = config.input.width, h = config.input.height;
        if (w<=0 || h<=0 || (long long)w*h>6000000) return NULL;
        if (MAX(w,h)>maxSide) {
            double scale = maxSide/(double)MAX(w,h);
            config.options.use_scaling = 1;
            config.options.scaled_width = w = MAX(1,(int)round(w*scale));
            config.options.scaled_height = h = MAX(1,(int)round(h*scale));
        }
        uint8_t *pixels = malloc(4*w*h);
        if (!pixels) return NULL;
        config.output.colorspace = MODE_bgrA;
        config.output.is_external_memory = 1;
        config.output.u.RGBA.rgba = pixels;
        config.output.u.RGBA.stride = 4*w;
        config.output.u.RGBA.size = 4*w*h;
        VP8StatusCode status = WebPDecode(data.bytes,data.length,&config);
        WebPFreeDecBuffer(&config.output);
        if (status!=VP8_STATUS_OK) { free(pixels); return NULL; }
        CGDataProviderRef provider = CGDataProviderCreateWithData(NULL,pixels,4*w*h,releasePixels);
        if (!provider) { free(pixels); return NULL; }
        CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
        CGImageRef image = CGImageCreate(w,h,8,32,4*w,rgb,kCGBitmapByteOrder32Little|kCGImageAlphaPremultipliedFirst,
                                        provider,NULL,YES,kCGRenderingIntentDefault);
        CGColorSpaceRelease(rgb);
        CGDataProviderRelease(provider);
        return image;
    }
    CGImageSourceRef source = CGImageSourceCreateWithData((__bridge CFDataRef)data,NULL);
    if (!source) return NULL;
    NSDictionary *opts = @{(__bridge NSString *)kCGImageSourceCreateThumbnailFromImageAlways:@YES,
                           (__bridge NSString *)kCGImageSourceCreateThumbnailWithTransform:@YES,
                           (__bridge NSString *)kCGImageSourceThumbnailMaxPixelSize:@(maxSide)};
    CGImageRef image = CGImageSourceCreateThumbnailAtIndex(source,0,(__bridge CFDictionaryRef)opts);
    CFRelease(source);
    return image;
}

CGSize DockFitSize(CGSize image, CGSize screen) {
    if (image.width<=0 || image.height<=0 || screen.width<=0 || screen.height<=0) return CGSizeZero;
    CGFloat scale = MIN(screen.width/image.width,screen.height/image.height);
    return CGSizeMake(MAX(1,round(image.width*scale)),MAX(1,round(image.height*scale)));
}

// Double tapping a letterboxed photo fills the screen around the tapped detail.
// Keep the zoom useful for near-matching aspect ratios and very wide panoramas.
CGRect DockZoomRect(CGSize photo, CGSize screen, CGPoint point) {
    CGFloat fill = MAX(screen.width/photo.width,screen.height/photo.height);
    CGFloat scale = MIN(4,fill<1.1 ? 2 : fill);
    CGFloat w = screen.width/scale, h = screen.height/scale;
    return CGRectMake(MAX(0,MIN(point.x-w/2,photo.width-w)),MAX(0,MIN(point.y-h/2,photo.height-h)),w,h);
}

NSUInteger DockNearestPage(CGFloat offset, CGFloat stride, NSUInteger count) {
    if (!count || stride<=0 || offset<=0) return 0;
    return MIN(count-1,(NSUInteger)floor(offset/stride+0.5));
}

@implementation DockPreviewCache {
    NSMutableDictionary *_entries;
    NSMutableArray *_oldestFirst;
    NSUInteger _used, _limit;
}
- (instancetype)initWithByteLimit:(NSUInteger)limit {
    if ((self = [super init])) {
        _limit = limit;
        _entries = [NSMutableDictionary dictionary];
        _oldestFirst = [NSMutableArray array];
    }
    return self;
}
- (id)objectForKey:(NSString *)key {
    NSArray *entry = _entries[key];
    if (!entry) return nil;
    [_oldestFirst removeObject:key];
    [_oldestFirst addObject:key];
    return entry[0];
}
- (void)remove:(NSString *)key {
    _used -= [_entries[key][1] unsignedIntegerValue];
    [_entries removeObjectForKey:key];
    [_oldestFirst removeObject:key];
}
- (void)setObject:(id)object forKey:(NSString *)key cost:(NSUInteger)cost {
    if (!object || !cost || cost>_limit) return;
    if (_entries[key]) [self remove:key];
    // Bound both image storage and bookkeeping for very small responses.
    while (_used>_limit-cost || _oldestFirst.count>=128) [self remove:_oldestFirst[0]];
    _entries[key] = @[object,@(cost)];
    [_oldestFirst addObject:key];
    _used += cost;
}
@end
