#import "Classic.h"
#import "Settings.h"
#import "Details.h"
#import "Account.h"
#import "TileStorage.h"

static UITableViewCell *row(NSString *title,NSString *value,BOOL disclosure) {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:nil];
    cell.textLabel.text = title;
    cell.detailTextLabel.text = value;
    cell.detailTextLabel.adjustsFontSizeToFitWidth = YES;
    cell.detailTextLabel.minimumScaleFactor = 0.75;
    if (disclosure) cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    else cell.selectionStyle = UITableViewCellSelectionStyleNone;
    return cell;
}

@interface Settings () <UIAlertViewDelegate>
@property(nonatomic, strong) UITableViewCell *limitCell, *clearCell;
@property(nonatomic, strong) UIStepper *limit;
@property(nonatomic, strong) UISwitch *automatic;
@end

@implementation Settings
- (instancetype)init { return [super initWithStyle:UITableViewStyleGrouped]; }
- (void)viewDidLoad {
    [super viewDidLoad];
    DockStyleTable(self.tableView);
    self.title = @"Settings";
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone target:self action:@selector(done)];
    NSUserDefaults *prefs = NSUserDefaults.standardUserDefaults;
    _automatic = [UISwitch new];
    _automatic.on = [prefs boolForKey:@"automatic"];
    [_automatic addTarget:self action:@selector(automaticChanged) forControlEvents:UIControlEventValueChanged];
    _limit = [[UIStepper alloc] initWithFrame:CGRectMake(0,0,94,27)];
    _limit.maximumValue = DockMaximumCacheMB;
    _limit.stepValue = 5;
    _limit.value = DockCacheLimitMB(prefs);
    _limit.accessibilityLabel = @"Thumbnail cache limit";
    [_limit addTarget:self action:@selector(limitChanged) forControlEvents:UIControlEventValueChanged];
    _limitCell = row(@"Cache Limit",nil,NO);
    _limitCell.accessoryView = _limit;
    [self updateLimit];
    _clearCell = row(@"Clear Cache",@"…",NO);
    _clearCell.selectionStyle = UITableViewCellSelectionStyleBlue;
    _clearCell.textLabel.textColor = [UIColor colorWithRed:0.18 green:0.31 blue:0.53 alpha:1];
    [self updateUsage];
}
- (void)done { [self dismissViewControllerAnimated:YES completion:nil]; }
- (void)automaticChanged {
    [NSUserDefaults.standardUserDefaults setBool:_automatic.on forKey:@"automatic"];
    [_photos setAutoUpload:_automatic.on];
}
- (void)updateLimit {
    NSString *value = _limit.value ? [NSString stringWithFormat:@"%.0f MB",_limit.value] : @"Off";
    _limitCell.detailTextLabel.text = value;
    _limit.accessibilityValue = value;
    [_limitCell setNeedsLayout];
}
- (void)limitChanged {
    [self updateLimit];
    [NSUserDefaults.standardUserDefaults setInteger:(NSUInteger)_limit.value forKey:DockCacheLimitKey];
    [_photos setDiskLimitMB:(NSUInteger)_limit.value];
    [self updateUsage];
}
- (void)updateUsage {
    __weak Settings *weak = self;
    [_photos diskUsage:^(unsigned long long bytes) {
        weak.clearCell.detailTextLabel.text = [NSString stringWithFormat:@"%.1f MB",bytes/(double)DockBytesPerMB];
        [weak.clearCell setNeedsLayout];
    }];
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)view { return 3; }
- (NSInteger)tableView:(UITableView *)view numberOfRowsInSection:(NSInteger)section { return 2; }
- (NSString *)tableView:(UITableView *)view titleForHeaderInSection:(NSInteger)section {
    return @[@"Connection",@"Backup",@"Storage"][section];
}
- (NSString *)tableView:(UITableView *)view titleForFooterInSection:(NSInteger)section {
    if (section!=2) return nil;
    NSString *version = [NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"];
    return version ? [@"PhotoDock " stringByAppendingString:version] : @"PhotoDock";
}
- (UITableViewCell *)tableView:(UITableView *)view cellForRowAtIndexPath:(NSIndexPath *)path {
    if (path.section==0) {
        if (path.row) return row(@"Wi-Fi",[NSUserDefaults.standardUserDefaults stringForKey:@"wifi"],NO);
        NSURL *url = [NSURL URLWithString:DockSavedRoot()];
        return row(@"Server",url.port ? [NSString stringWithFormat:@"%@:%@",url.host,url.port] : url.host,YES);
    }
    if (path.section==1) {
        if (path.row) return row(@"Backup History",nil,YES);
        UITableViewCell *cell = row(@"Auto Upload",nil,NO);
        cell.accessoryView = _automatic;
        return cell;
    }
    return path.row ? _clearCell : _limitCell;
}
- (void)tableView:(UITableView *)view didSelectRowAtIndexPath:(NSIndexPath *)path {
    [view deselectRowAtIndexPath:path animated:YES];
    if (path.section==0 && !path.row) {
        Connection *connection = [Connection new];
        connection.connected = YES;
        connection.apply = _apply;
        [self.navigationController pushViewController:connection animated:YES];
    } else if (path.section==1 && path.row) {
        [self.navigationController pushViewController:[Details history:_photos.backupHistory] animated:YES];
    } else if (path.section==2 && path.row) {
        [[[UIAlertView alloc] initWithTitle:@"Clear Cache?" message:@"Remove offline thumbnails and photo details. Your photos and backup history stay intact." delegate:self cancelButtonTitle:@"Cancel" otherButtonTitles:@"Clear",nil] show];
    }
}
- (void)alertView:(UIAlertView *)alert clickedButtonAtIndex:(NSInteger)button {
    if (button!=1) return;
    _clearCell.detailTextLabel.text = @"Clearing…";
    __weak Settings *weak = self;
    [_photos clearCache:^{ [weak updateUsage]; }];
}
@end

@interface Connection () <UITextFieldDelegate,UIAlertViewDelegate>
@property(nonatomic, strong) UITextField *address,*field;
@property(nonatomic, copy) NSString *keyRoot;
@property(nonatomic, strong) UISwitch *automatic;
@property(nonatomic, strong) FerryTransfer *check;
@end
@implementation Connection
- (instancetype)init { return [super initWithStyle:UITableViewStyleGrouped]; }
- (UITextField *)input:(NSString *)placeholder secure:(BOOL)secure {
    UITextField *field = [[UITextField alloc] initWithFrame:CGRectMake(12,10,274,25)];
    field.font = [UIFont systemFontOfSize:16];
    field.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    field.autocorrectionType = UITextAutocorrectionTypeNo;
    field.autocapitalizationType = UITextAutocapitalizationTypeNone;
    field.secureTextEntry = secure;
    field.placeholder = placeholder;
    field.keyboardType = secure ? UIKeyboardTypeASCIICapable : UIKeyboardTypeURL;
    field.returnKeyType = secure ? UIReturnKeyDone : UIReturnKeyNext;
    field.clearButtonMode = UITextFieldViewModeWhileEditing;
    field.delegate = self;
    return field;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    DockStyleTable(self.tableView);
    self.title = _connected ? @"Server" : @"Connect to Immich";
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:_connected ? @"Save" : @"Connect"
        style:UIBarButtonItemStyleDone target:self action:@selector(save)];
    _address = [self input:@"https://photos.example.com" secure:NO];
    _address.text = DockServerAddress(DockSavedRoot());
    _address.accessibilityLabel = @"Immich address";
    [_address addTarget:self action:@selector(addressChanged) forControlEvents:UIControlEventEditingChanged];
    _field = [self input:_connected ? @"Saved key" : @"Enter your Immich API key" secure:YES];
    _field.accessibilityLabel = @"API key";
    _automatic = [UISwitch new];
    _automatic.on = !_connected;
}
- (void)addressChanged {
    // Never carry a typed secret over to another destination either.
    _field.text = @"";
    _keyRoot = nil;
    _field.placeholder = _connected && [DockServerRoot(_address.text) isEqual:DockSavedRoot()] ? @"Saved key" : @"Enter a key for this server";
}
- (void)textFieldDidBeginEditing:(UITextField *)field {
    if (field==_field && !_field.text.length) _keyRoot = DockServerRoot(_address.text);
}
// A paired Mac can prefill the field once over USB on Cydia installations.
// This is never enabled on a network socket. Remove the temporary file before using it.
- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (!_connected && !_field.text.length) [self checkUSB];
}
- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(checkUSB) object:nil];
}
- (void)checkUSB {
    if (_connected || _field.text.length || !self.view.window) return;
    NSString *path = @"/var/mobile/Media/PhotoFerry-pair";
    NSFileManager *fm = [NSFileManager defaultManager];
    if ([fm fileExistsAtPath:path]) {
        NSString *state = [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:NULL];
        if ([state isEqual:@"request"]) {
            [@"ready" writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:NULL];
        } else if ([state hasPrefix:@"key "] && state.length > 4 && state.length < 1024 &&
                   [fm removeItemAtPath:path error:NULL]) {
            _keyRoot = DockServerRoot(_address.text);
            _field.text = [state substringFromIndex:4];
            NSLog(@"PhotoDock USB setup received");
            return;
        }
    }
    [self performSelector:@selector(checkUSB) withObject:nil afterDelay:1.0];
}
- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [_check cancel];
    _check = nil;
}
- (void)alert:(NSString *)message {
    [[[UIAlertView alloc] initWithTitle:@"PhotoDock" message:message delegate:nil cancelButtonTitle:@"OK" otherButtonTitles:nil] show];
}
- (BOOL)textFieldShouldReturn:(UITextField *)field {
    if (field==_address) [_field becomeFirstResponder];
    else [field resignFirstResponder];
    return YES;
}
- (void)save {
    [self.view endEditing:YES];
    NSString *root = DockServerRoot(_address.text);
    if (!root) { [self alert:@"Enter an http:// or https:// address without a username, password or query."]; return; }
    NSString *key = [_field.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (_connected && [root isEqual:DockSavedRoot()] && (!key.length || [key isEqual:DockSavedClient().key])) {
        [self.navigationController popViewControllerAnimated:YES]; return;
    }
    if (!key.length || ![_keyRoot isEqual:root] || [key rangeOfCharacterFromSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].location!=NSNotFound) {
        [self alert:@"Enter the API key for this server."]; return;
    }
    NSString *wifi = DockNetwork();
    if (!wifi.length) { [self alert:@"Join a trusted Wi-Fi network first."]; return; }
    FerryAPI *api = DockClient(root,key,wifi);
    self.navigationItem.rightBarButtonItem.enabled = NO;
    self.tableView.userInteractionEnabled = NO;
    self.title = @"Checking…";
    __weak Connection *weak = self;
    _check = [api page:nil reply:^(id page,NSString *problem) {
        Connection *form = weak;
        if (!form) return;
        form.check = nil;
        form.tableView.userInteractionEnabled = YES;
        form.navigationItem.rightBarButtonItem.enabled = YES;
        form.title = form.connected ? @"Server" : @"Connect to Immich";
        if (problem) { [form alert:problem]; return; }
        if (![DockNetwork() isEqual:wifi]) { [form alert:@"Wi-Fi changed. Please try again."]; return; }
        if (!DockSaveConnection(api,wifi)) { [form alert:@"Could not save your API key."]; return; }
        form.apply(api,form.automatic.on);
    }];
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)view { return 3; }
- (NSInteger)tableView:(UITableView *)view numberOfRowsInSection:(NSInteger)section { return 1; }
- (NSString *)tableView:(UITableView *)view titleForHeaderInSection:(NSInteger)section {
    if (section==0) return @"Server Address";
    if (section==1) return @"API Key";
    return nil;
}
- (NSString *)tableView:(UITableView *)view titleForFooterInSection:(NSInteger)section {
    if (section==0) return @"Use trusted Wi-Fi. HTTP is unencrypted.";
    if (section==1 && _connected) return @"A new server or key starts a separate backup history with Auto Upload off.";
    if (section==2 && !_connected) return @"Back up Camera Roll photos when PhotoDock opens on this Wi-Fi.";
    return nil;
}
- (UITableViewCell *)tableView:(UITableView *)view cellForRowAtIndexPath:(NSIndexPath *)path {
    if (path.section<=1) {
        UITableViewCell *cell = row(nil,nil,NO);
        UITextField *field = path.section ? _field : _address;
        field.frame = CGRectMake(12,10,cell.contentView.bounds.size.width-24,25);
        [cell.contentView addSubview:field];
        return cell;
    }
    if (!_connected) {
        UITableViewCell *cell = row(@"Auto Upload",nil,NO);
        cell.accessoryView = _automatic;
        return cell;
    }
    UITableViewCell *cell = row(@"Disconnect",nil,NO);
    cell.selectionStyle = UITableViewCellSelectionStyleBlue;
    cell.textLabel.textColor = [UIColor colorWithRed:0.75 green:0.04 blue:0.06 alpha:1];
    return cell;
}
- (void)tableView:(UITableView *)view didSelectRowAtIndexPath:(NSIndexPath *)path {
    [view deselectRowAtIndexPath:path animated:YES];
    if (path.section<=1) [(path.section ? _field : _address) becomeFirstResponder];
    else [self.view endEditing:YES];
    if (path.section==2 && _connected) [[[UIAlertView alloc] initWithTitle:@"Disconnect?" message:@"Remove this key and offline cache. Photos on the phone and server stay intact."
        delegate:self cancelButtonTitle:@"Cancel" otherButtonTitles:@"Disconnect",nil] show];
}
- (void)alertView:(UIAlertView *)alert clickedButtonAtIndex:(NSInteger)button {
    if (button==1) _apply(nil,NO);
}
@end
