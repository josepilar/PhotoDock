#import <UIKit/UIKit.h>
#import "FerryAPI.h"
@class LocalPhotos;
@class Thumbnails, DockPreviewCache;

@class PhotoPage;
@protocol PhotoPageDelegate <NSObject>
- (void)pageDidLoad:(PhotoPage *)page;
- (void)pageDidZoom:(PhotoPage *)page;
@end

@interface PhotoPage : UIView
@property(nonatomic, weak) id<PhotoPageDelegate> delegate;
@property(nonatomic, readonly) UIImage *preview;
@property(nonatomic, readonly) BOOL failed, zoomed;
@property(nonatomic, readonly) BOOL thumbnailOnly;
@property(nonatomic, weak) Thumbnails *offlineTiles;
@property(nonatomic, weak) DockPreviewCache *recentImages, *previewData;
- (instancetype)initWithThumbnail:(UIImage *)tile;
- (void)load:(NSString *)identifier from:(FerryAPI *)api local:(LocalPhotos *)local metadata:(NSDictionary *)metadata;
- (void)toggleZoomAt:(CGPoint)point;
- (void)resetZoom;
@end
