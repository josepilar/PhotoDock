#import "Classic.h"
#import "Details.h"

static NSString *timestamp(NSDate *date) {
    if (!date) return @"Not yet";
    return [NSDateFormatter localizedStringFromDate:date dateStyle:NSDateFormatterShortStyle timeStyle:NSDateFormatterShortStyle];
}

@implementation Details {
    NSMutableArray *_headers, *_sections;
}
- (instancetype)init {
    if ((self=[super initWithStyle:UITableViewStyleGrouped])) {
        _headers = [NSMutableArray array];
        _sections = [NSMutableArray array];
    }
    return self;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    DockStyleTable(self.tableView);
}
- (void)add:(NSString *)header rows:(NSArray *)rows {
    if (!rows.count) return;
    [_headers addObject:header];
    [_sections addObject:rows];
}
+ (Details *)photo:(NSDictionary *)m {
    Details *page = [Details new];
    page.title = @"Photo Info";
    page.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone target:page action:@selector(close)];
    NSMutableArray *file = [NSMutableArray array], *camera = [NSMutableArray array];
    if (m[@"originalFileName"]) [file addObject:@[@"File",m[@"originalFileName"]]];
    NSString *date = m[@"dateTimeOriginal"] ?: m[@"localDateTime"] ?: m[@"fileCreatedAt"];
    if (date.length>=16) {
        NSString *label = [[date substringToIndex:16] stringByReplacingOccurrencesOfString:@"T" withString:@" "];
        if ([date hasSuffix:@"Z"]) label = [label stringByAppendingString:@" UTC"];
        [file addObject:@[@"Taken",label]];
    }
    NSNumber *w = m[@"width"] ?: m[@"exifImageWidth"], *h = m[@"height"] ?: m[@"exifImageHeight"];
    if (w && h) [file addObject:@[@"Resolution",[NSString stringWithFormat:@"%@ × %@",w,h]]];
    if (m[@"fileSizeInByte"]) [file addObject:@[@"Size",[NSByteCountFormatter stringFromByteCount:[m[@"fileSizeInByte"] longLongValue] countStyle:NSByteCountFormatterCountStyleFile]]];
    if (!file.count) [file addObject:@[@"Photo",@"Details unavailable"]];
    [page add:@"Original" rows:file];
    if (m[@"make"]) [camera addObject:@[@"Make",m[@"make"]]];
    if (m[@"model"]) [camera addObject:@[@"Camera",m[@"model"]]];
    if (m[@"lensModel"]) [camera addObject:@[@"Lens",m[@"lensModel"]]];
    if (m[@"focalLength"]) [camera addObject:@[@"Focal Length",[NSString stringWithFormat:@"%@ mm",m[@"focalLength"]]]];
    if (m[@"fNumber"]) [camera addObject:@[@"Aperture",[NSString stringWithFormat:@"ƒ/%@",m[@"fNumber"]]]];
    if (m[@"exposureTime"]) [camera addObject:@[@"Exposure",[NSString stringWithFormat:@"%@ s",m[@"exposureTime"]]]];
    if (m[@"iso"]) [camera addObject:@[@"ISO",[m[@"iso"] description]]];
    [page add:@"Camera & EXIF" rows:camera];
    return page;
}
+ (Details *)history:(NSDictionary *)history {
    Details *page = [Details new];
    page.title = @"Backup History";
    [page add:([history[@"busy"] boolValue] ? @"Syncing Camera Roll" : @"Camera Roll")
        rows:@[@[@"Last Sync",timestamp(history[@"success"])],@[@"Pending",[history[@"pending"] description] ?: @"—"],
               @[@"Failed",[history[@"failed"] description] ?: @"—"]]];
    NSMutableArray *rows = [NSMutableArray array];
    for (NSDictionary *run in history[@"runs"]) {
        NSString *summary = [run[@"problem"] length] ? run[@"problem"] :
            ([run[@"count"] integerValue] ? [NSString stringWithFormat:@"%@ uploaded",run[@"count"]] : @"Up to date");
        [rows addObject:@[timestamp(run[@"date"]),summary,@YES]];
    }
    if (!rows.count) [rows addObject:@[@"No completed syncs",@"Tap Sync in the gallery to start.",@YES]];
    [page add:@"Recent Activity" rows:rows];
    return page;
}
- (void)close { [self dismissViewControllerAnimated:YES completion:nil]; }
- (NSInteger)numberOfSectionsInTableView:(UITableView *)view { return _sections.count; }
- (NSInteger)tableView:(UITableView *)view numberOfRowsInSection:(NSInteger)section { return [_sections[section] count]; }
- (NSString *)tableView:(UITableView *)view titleForHeaderInSection:(NSInteger)section { return _headers[section]; }
- (CGFloat)tableView:(UITableView *)view heightForRowAtIndexPath:(NSIndexPath *)path {
    return [_sections[path.section][path.row] count]>2 ? 60 : 44;
}
- (UITableViewCell *)tableView:(UITableView *)view cellForRowAtIndexPath:(NSIndexPath *)path {
    NSArray *row = _sections[path.section][path.row];
    UITableViewCellStyle style = row.count>2 ? UITableViewCellStyleSubtitle : UITableViewCellStyleValue1;
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:style reuseIdentifier:nil];
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    cell.textLabel.text = row[0];
    cell.detailTextLabel.text = row[1];
    cell.detailTextLabel.adjustsFontSizeToFitWidth = YES;
    cell.detailTextLabel.minimumScaleFactor = 0.72;
    if (row.count>2) cell.detailTextLabel.numberOfLines = 2;
    return cell;
}
@end
