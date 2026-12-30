#import "WDDock.h"
#import "WDUtil.h"

static const CGFloat kRound = 48, kPeek = 24, kGap = 60;
static const NSUInteger kMax = 6;

@interface WDRoot : UIViewController
@end
@implementation WDRoot
- (UIInterfaceOrientationMask)supportedInterfaceOrientations { return UIInterfaceOrientationMaskPortrait; }
@end

UIWindow *WDMakeWindow(UIWindowLevel level) {
    UIWindowScene *scene = nil;
    for (UIScene *item in UIApplication.sharedApplication.connectedScenes) {
        if (![item isKindOfClass:UIWindowScene.class] || ((UIWindowScene *)item).screen != UIScreen.mainScreen) continue;
        if (!scene || item.activationState == UISceneActivationStateForegroundActive) scene = (UIWindowScene *)item;
    }
    if (!scene) return nil;
    UIWindow *window = [[UIWindow alloc] initWithWindowScene:scene];
    window.windowLevel = level;
    window.backgroundColor = UIColor.clearColor;
    window.rootViewController = [WDRoot new];
    return window;
}

#pragma mark - Một bong bóng

@interface WDRound : UIControl
- (void)showApp:(NSString *)bundleID;       // nil: dấu cộng
@property (nonatomic) NSInteger count;
@property (nonatomic) BOOL countOnLeft;
@end

@implementation WDRound {
    UIImageView *_picture;
    UILabel *_dot;
}

- (instancetype)init {
    if ((self = [super initWithFrame:CGRectMake(0, 0, kRound, kRound)])) {
        _picture = [[UIImageView alloc] initWithFrame:self.bounds];
        _picture.backgroundColor = UIColor.whiteColor;
        _picture.layer.cornerRadius = kRound / 2;
        _picture.layer.borderWidth = 2;
        _picture.layer.borderColor = UIColor.systemOrangeColor.CGColor;
        _picture.clipsToBounds = YES;
        [self addSubview:_picture];
        _dot = [UILabel new];
        _dot.font = [UIFont systemFontOfSize:11 weight:UIFontWeightSemibold];
        _dot.textColor = UIColor.whiteColor;
        _dot.textAlignment = NSTextAlignmentCenter;
        _dot.backgroundColor = UIColor.systemRedColor;
        _dot.layer.cornerRadius = 9;
        _dot.clipsToBounds = YES;
        _dot.hidden = YES;
        [self addSubview:_dot];
        self.isAccessibilityElement = YES;
        self.accessibilityTraits = UIAccessibilityTraitButton;
    }
    return self;
}

- (void)showApp:(NSString *)bundleID {
    if (bundleID) {
        _picture.image = WDAppIcon(bundleID) ?: [UIImage systemImageNamed:@"app.fill"];
        _picture.contentMode = UIViewContentModeScaleAspectFill;
    } else {
        _picture.image = [UIImage systemImageNamed:@"plus" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:20 weight:UIImageSymbolWeightSemibold]];
        _picture.contentMode = UIViewContentModeCenter;
        _picture.tintColor = UIColor.darkGrayColor;
    }
    self.accessibilityLabel = bundleID ? WDAppName(bundleID) : @"Thêm app";
}

- (void)setCount:(NSInteger)count {
    _count = count;
    _dot.hidden = count <= 0;
    _dot.text = count > 99 ? @"99+" : [NSString stringWithFormat:@"%ld", (long)count];
    CGFloat width = count > 99 ? 30 : count > 9 ? 24 : 18;
    _dot.frame = CGRectMake(_countOnLeft ? -5 : kRound + 5 - width, -5, width, 18);
}

@end

#pragma mark -

@interface WDDock () <UITableViewDataSource, UITableViewDelegate>
@end

@implementation WDDock {
    UIWindow *_tabWindow, *_listWindow;
    WDRound *_tab;
    UIView *_shade, *_picker;
    UITableView *_table;
    NSMutableArray<UIView *> *_column;
    NSArray<NSDictionary *> *_installed;
    NSMutableArray<NSString *> *_apps;
    NSTimer *_timer;
    CGPoint _grab;
    CGFloat _y;
    BOOL _right, _visible;
}

- (instancetype)init {
    if ((self = [super init])) {
        CGFloat height = UIScreen.mainScreen.bounds.size.height;
        _right = WDNumber(@"tabRight", 1) != 0;
        _y = MIN(MAX(WDNumber(@"tabY", 0.42), 0.08), 0.88) * height;
        _column = [NSMutableArray array];
        NSArray *saved = WDStrings(@"apps");
        _apps = [NSMutableArray array];
        for (NSString *app in saved ?: @[@"vn.com.vng.zingalo", @"com.facebook.Messenger"]) if (WDAppName(app) && _apps.count < kMax) [_apps addObject:app];
        NSString *last = WDStrings(@"last").firstObject;
        _current = [_apps containsObject:last] ? last : _apps.firstObject;
    }
    return self;
}

- (void)setCurrent:(NSString *)current {
    _current = [current copy];
    [_tab showApp:_current];
    if (current) WDSetStrings(@"last", @[current]);
}

#pragma mark Mẩu ló ra ở mép

// Cửa sổ rộng 60, chỉ lọt vào màn hình một nửa nên phần còn lại nằm khuất ngoài mép.
- (CGRect)tabFrame:(BOOL)shown {
    CGFloat width = UIScreen.mainScreen.bounds.size.width, inside = shown ? kPeek + 6 : 0;
    return CGRectMake(_right ? width - inside : inside - 60, _y, 60, 60);
}

- (void)setVisible:(BOOL)visible animated:(BOOL)animated {
    if (!_tabWindow && visible) [self buildTab];
    if (!_tabWindow) return;
    if (!visible) [self collapse:NO];
    if (visible == _visible) return;
    _visible = visible;
    [_timer invalidate];
    _timer = nil;
    if (visible) {
        [self readCounts];
        _timer = [NSTimer scheduledTimerWithTimeInterval:5 target:self selector:@selector(readCounts) userInfo:nil repeats:YES];
        _timer.tolerance = 2;
        _tabWindow.hidden = NO;
        if (animated) _tabWindow.frame = [self tabFrame:NO];
    }
    [UIView animateWithDuration:animated ? 0.25 : 0 animations:^{ self->_tabWindow.frame = [self tabFrame:visible]; } completion:^(BOOL finished) {
        if (!self->_visible) self->_tabWindow.hidden = YES;
    }];
}

- (void)buildTab {
    _tabWindow = WDMakeWindow(UIWindowLevelStatusBar + 58);
    if (!_tabWindow) return;
    _tab = [WDRound new];
    _tab.frame = CGRectMake(6, 6, kRound, kRound);
    _tab.countOnLeft = _right;
    [_tab showApp:_current];
    [_tab addTarget:self action:@selector(expand) forControlEvents:UIControlEventTouchUpInside];
    [_tab addGestureRecognizer:[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(dragged:)]];
    [_tab addGestureRecognizer:[[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(held:)]];
    _tabWindow.frame = [self tabFrame:YES];
    [_tabWindow.rootViewController.view addSubview:_tab];
}

- (void)readCounts {
    NSInteger total = 0;
    for (NSString *app in _apps) total += WDAppBadge(app);
    _tab.count = total;
}

- (void)dragged:(UIPanGestureRecognizer *)pan {
    CGPoint touch = [pan locationInView:_tabWindow];
    CGRect frame = _tabWindow.frame;
    CGSize screen = UIScreen.mainScreen.bounds.size;
    if (pan.state == UIGestureRecognizerStateBegan) _grab = touch;
    frame.origin.x += touch.x - _grab.x;
    frame.origin.y += touch.y - _grab.y;
    if (pan.state < UIGestureRecognizerStateEnded) {
        _tabWindow.frame = frame;
        return;
    }
    _right = CGRectGetMidX(frame) > screen.width / 2;
    _y = MIN(MAX(frame.origin.y, screen.height * 0.08), screen.height * 0.88);
    WDSetNumber(@"tabRight", _right);
    WDSetNumber(@"tabY", _y / screen.height);
    _tab.countOnLeft = _right;
    _tab.count = _tab.count;
    [UIView animateWithDuration:0.25 animations:^{ self->_tabWindow.frame = [self tabFrame:YES]; }];
}

- (void)held:(UILongPressGestureRecognizer *)press {
    if (press.state != UIGestureRecognizerStateBegan) return;
    UIPasteboard.generalPasteboard.string = WDLogText() ?: @"Chưa có nhật ký";
    [[UINotificationFeedbackGenerator new] notificationOccurred:UINotificationFeedbackTypeSuccess];
}

#pragma mark Cột app

- (void)expand {
    if (!_listWindow) {
        _listWindow = WDMakeWindow(UIWindowLevelStatusBar + 59);
        if (!_listWindow) return;
        _listWindow.frame = UIScreen.mainScreen.bounds;
        _shade = [[UIView alloc] initWithFrame:_listWindow.bounds];
        _shade.backgroundColor = [UIColor colorWithWhite:0 alpha:0.45];
        [_shade addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(shadeTapped)]];
        [_listWindow.rootViewController.view addSubview:_shade];
    }
    [self clearColumn];
    CGSize screen = _listWindow.bounds.size;
    NSUInteger total = _apps.count + 1;
    CGFloat height = total * kGap;
    CGFloat top = MIN(MAX(_y + 30 - height / 2, 70), screen.height - 60 - height);
    CGFloat x = _right ? screen.width - kRound / 2 - 14 : kRound / 2 + 14;
    CGPoint from = CGPointMake(_right ? screen.width : 0, _y + 30);
    _shade.alpha = 0;
    for (NSUInteger i = 0; i < total; i++) {
        NSString *app = i < _apps.count ? _apps[i] : nil;
        WDRound *round = [WDRound new];
        [round showApp:app];
        round.countOnLeft = _right;
        round.count = app ? WDAppBadge(app) : 0;
        round.tag = i;
        round.center = from;
        [round addTarget:self action:@selector(roundTapped:) forControlEvents:UIControlEventTouchUpInside];
        UILabel *name = [UILabel new];
        name.text = app ? WDAppName(app) : @"Thêm app";
        name.font = [UIFont systemFontOfSize:15 weight:UIFontWeightMedium];
        name.textColor = UIColor.whiteColor;
        [name sizeToFit];
        name.alpha = 0;
        CGPoint to = CGPointMake(x, top + kGap * (i + 0.5));
        CGFloat side = kRound / 2 + 14 + name.bounds.size.width / 2;
        name.center = CGPointMake(_right ? x - side : x + side, to.y);
        name.isAccessibilityElement = NO;
        // Không nằm trong _shade, nếu không chạm vào app lại bị tính là chạm ra ngoài.
        UIView *root = _listWindow.rootViewController.view;
        [root addSubview:name];
        [root addSubview:round];
        [_column addObject:round];
        [_column addObject:name];
        [UIView animateWithDuration:0.3 delay:0 usingSpringWithDamping:0.82 initialSpringVelocity:0 options:UIViewAnimationOptionAllowUserInteraction animations:^{
            round.center = to;
            name.alpha = 1;
        } completion:nil];
    }
    _listWindow.hidden = NO;
    _tabWindow.hidden = YES;
    [UIView animateWithDuration:0.2 animations:^{ self->_shade.alpha = 1; }];
}

- (void)clearColumn {
    for (UIView *view in _column) [view removeFromSuperview];
    [_column removeAllObjects];
}

- (void)collapse:(BOOL)animated {
    if (!_listWindow || _listWindow.hidden) return;
    void (^finish)(BOOL) = ^(BOOL finished) {
        self->_listWindow.hidden = YES;
        [self clearColumn];
        [self->_picker removeFromSuperview];
        self->_picker = nil;
        self->_table = nil;
        self->_tabWindow.hidden = !self->_visible;
    };
    if (!animated) {
        finish(YES);
        return;
    }
    CGPoint to = CGPointMake(_right ? _listWindow.bounds.size.width : 0, _y + 30);
    [UIView animateWithDuration:0.18 animations:^{
        self->_shade.alpha = 0;
        self->_picker.alpha = 0;
        for (UIView *view in self->_column) {
            view.alpha = 0;
            if ([view isKindOfClass:WDRound.class]) view.center = to;
        }
    } completion:finish];
}

- (void)shadeTapped {
    [self collapse:YES];
}

- (void)roundTapped:(WDRound *)round {
    if ((NSUInteger)round.tag >= _apps.count) {
        [self showPicker];
        return;
    }
    NSString *app = _apps[round.tag];
    [self collapse:NO];
    self.current = app;
    if (self.onPick) self.onPick(app);
}

#pragma mark Chọn app

- (void)showPicker {
    [self clearColumn];
    NSArray *chosen = _apps.copy;
    _installed = [WDInstalledApps() sortedArrayUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        BOOL first = [chosen containsObject:a[@"id"]], second = [chosen containsObject:b[@"id"]];
        if (first != second) return first ? NSOrderedAscending : NSOrderedDescending;
        return [a[@"name"] localizedStandardCompare:b[@"name"]];
    }];
    CGSize screen = _listWindow.bounds.size;
    _picker = [[UIView alloc] initWithFrame:CGRectMake(20, screen.height * 0.17, screen.width - 40, screen.height * 0.66)];
    _picker.backgroundColor = UIColor.systemBackgroundColor;
    _picker.layer.cornerRadius = 18;
    _picker.layer.cornerCurve = kCACornerCurveContinuous;
    _picker.clipsToBounds = YES;
    UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(18, 0, screen.width - 140, 50)];
    title.text = [NSString stringWithFormat:@"Chọn tối đa %lu app", (unsigned long)kMax];
    title.font = [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];
    [_picker addSubview:title];
    UIButton *done = [UIButton buttonWithType:UIButtonTypeSystem];
    [done setTitle:@"Xong" forState:UIControlStateNormal];
    done.titleLabel.font = [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];
    done.frame = CGRectMake(_picker.bounds.size.width - 80, 0, 70, 50);
    [done addTarget:self action:@selector(shadeTapped) forControlEvents:UIControlEventTouchUpInside];
    [_picker addSubview:done];
    _table = [[UITableView alloc] initWithFrame:CGRectMake(0, 50, _picker.bounds.size.width, _picker.bounds.size.height - 50) style:UITableViewStylePlain];
    _table.dataSource = self;
    _table.delegate = self;
    _table.rowHeight = 54;
    [_picker addSubview:_table];
    [_listWindow.rootViewController.view addSubview:_picker];
}

- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section { return _installed.count; }

- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell = [table dequeueReusableCellWithIdentifier:@"app"] ?: [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"app"];
    NSDictionary *app = _installed[path.row];
    UIListContentConfiguration *content = [UIListContentConfiguration cellConfiguration];
    content.text = app[@"name"];
    content.image = WDAppIcon(app[@"id"]);
    content.imageProperties.maximumSize = CGSizeMake(34, 34);
    content.imageProperties.cornerRadius = 8;
    cell.contentConfiguration = content;
    cell.accessoryType = [_apps containsObject:app[@"id"]] ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
    return cell;
}

- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    [table deselectRowAtIndexPath:path animated:YES];
    NSString *app = _installed[path.row][@"id"];
    if ([_apps containsObject:app]) {
        [_apps removeObject:app];
    } else if (_apps.count < kMax) {
        [_apps addObject:app];
    } else {
        [[UINotificationFeedbackGenerator new] notificationOccurred:UINotificationFeedbackTypeWarning];
        return;
    }
    WDSetStrings(@"apps", _apps);
    if (![_apps containsObject:_current]) self.current = _apps.firstObject;
    [table reloadRowsAtIndexPaths:@[path] withRowAnimation:UITableViewRowAnimationNone];
    [self readCounts];
}

@end
