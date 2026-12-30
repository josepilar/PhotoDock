#import "Thumbnails.h"
#import <ImageIO/ImageIO.h>
#import <webp/decode.h>

static const CGBitmapInfo format = kCGBitmapByteOrder32Little | kCGImageAlphaPremultipliedFirst;

CGImageRef DockCreateThumbnail(NSData *pixels) {
    if (pixels.length != DockBytes) return NULL;
    CGDataProviderRef provider = CGDataProviderCreateWithCFData((__bridge CFDataRef)pixels);
    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    CGImageRef image = CGImageCreate(DockSide,DockSide,8,32,DockSide*4,rgb,format,provider,NULL,NO,kCGRenderingIntentDefault);
    CGColorSpaceRelease(rgb);
    CGDataProviderRelease(provider);
    return image;
}

NSData *DockThumbnailPixels(NSData *encoded) {
    if (!encoded.length) return nil;
    WebPDecoderConfig config;
    if (!WebPInitDecoderConfig(&config)) return nil;
    if (WebPGetFeatures(encoded.bytes,encoded.length,&config.input) == VP8_STATUS_OK) {
        NSMutableData *pixels = [NSMutableData dataWithLength:DockBytes];
        int w = config.input.width, h = config.input.height;
        if (w<=0 || h<=0 || (long long)w*h>6000000) return nil;
        // Crop before rescaling/chroma expansion, writing directly into the display buffer.
        int side = MIN(w,h);
        config.options.use_cropping = 1;
        config.options.crop_left = (w-side)/2;
        config.options.crop_top = (h-side)/2;
        config.options.crop_width = config.options.crop_height = side;
        config.options.use_scaling = side != DockSide;
        config.options.scaled_width = config.options.scaled_height = DockSide;
        config.output.colorspace = MODE_bgrA;
        config.output.is_external_memory = 1;
        config.output.u.RGBA.rgba = pixels.mutableBytes;
        config.output.u.RGBA.stride = DockSide*4;
        config.output.u.RGBA.size = DockBytes;
        VP8StatusCode status = WebPDecode(encoded.bytes,encoded.length,&config);
        WebPFreeDecBuffer(&config.output);
        return status==VP8_STATUS_OK ? pixels : nil;
    }
    // ImageIO handles JPEG/PNG orientation. Rasterize here so the main thread never
    // has to decompress a JPEG as the user scrolls.
    CGImageSourceRef source = CGImageSourceCreateWithData((__bridge CFDataRef)encoded,NULL);
    if (!source) return nil;
    NSDictionary *options = @{(__bridge id)kCGImageSourceCreateThumbnailFromImageAlways:@YES,
                              (__bridge id)kCGImageSourceCreateThumbnailWithTransform:@YES,
                              (__bridge id)kCGImageSourceThumbnailMaxPixelSize:@(DockSide*2)};
    CGImageRef image = CGImageSourceCreateThumbnailAtIndex(source,0,(__bridge CFDictionaryRef)options);
    CFRelease(source);
    if (!image) return nil;
    NSData *tile = DockTileFromImage(image);
    CGImageRelease(image);
    return tile;
}

NSData *DockTileFromImage(CGImageRef image) {
    if (!image) return nil;
    NSMutableData *pixels = [NSMutableData dataWithLength:DockBytes];
    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(pixels.mutableBytes,DockSide,DockSide,8,4*DockSide,rgb,format);
    CGColorSpaceRelease(rgb);
    if (!context) return nil;
    CGFloat w = CGImageGetWidth(image), h = CGImageGetHeight(image);
    CGFloat scale = DockSide/MIN(w,h);
    CGContextDrawImage(context,CGRectMake((DockSide-w*scale)/2,(DockSide-h*scale)/2,w*scale,h*scale),image);
    CGContextRelease(context);
    return pixels;
}
