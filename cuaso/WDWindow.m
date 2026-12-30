#import "WDWindow.h"
#import "WDDock.h"
#import "WDHost.h"
#import "WDUtil.h"
#import <notify.h>

// Còn file này lúc SpringBoard khởi động nghĩa là lần trước sập khi cửa sổ đang mở.
static NSString *const kMarker = @"/var/mobile/Library/Preferences/ChatHTPNCuaSo.dang-mo";
static const CGFloat kBar = 42;

// Lúc đầy màn, thanh này trong suốt nằm hai bên Dynamic Island: chỉ các nút nhận chạm, chỗ khác để app nhận.
@interface WDBar : UIView
@property (nonatomic) BOOL onlyButtons;
@end
@implementation WDBar
- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event {
    if (!self.onlyButtons) return [super pointInside:point withEvent:event];
    for (UIView *view in self.subviews) if ([view isKindOfClass:UIButton.class] && CGRectContainsPoint(view.frame, point)) return YES;
    return NO;
}
@end

@implementation WDWindow {
    WDBar *_bar;
    UIView *_grip;
    NSArray<UIButton *> *_buttons;
    NSString *_behind;          // app phía sau lúc mở khung
    int _moved;
    WDDock *_dock;
    NSString *_app;
    UIWindow *_window;
    __weak UIWindow *_previousKey;
    UIView *_card, *_clip, *_canvas;
    UILabel *_message, *_title;
    UIActivityIndicatorView *_spinner;
    WDHost *_host;
    CGFloat _top, _dragFrom, _dragTop;      // _top: mép trên của khung nửa màn, tính theo phần màn hình
    BOOL _minimized, _typing, _big;
    NSTimer *_frontTimer;
}

+ (instancetype)shared {
    static WDWindow *shared;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ shared = [WDWindow new]; });
    return shared;
}

- (instancetype)init {
    if ((self = [super init])) {
        _top = WDNumber(@"top", 0.25);      // giữa màn hình
        if ([NSFileManager.defaultManager fileExistsAtPath:kMarker]) {
            WDLog(@"Lần trước SpringBoard khởi động lại lúc cửa sổ đang mở, tự tắt bản thử");
            [NSFileManager.defaultManager removeItemAtPath:kMarker error:nil];
            WDSetEnabled(NO);
        }
        for (NSString *name in @[UIKeyboardDidShowNotification, UIKeyboardDidHideNotification]) {
            [NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
                if (self->_host) WDLog(@"Bàn phím của SpringBoard: %@ %@", name, note.userInfo[UIKeyboardFrameEndUserInfoKey]);
            }];
        }
    }
    return self;
}

static BOOL WDLocked(void) {
    static int token = NOTIFY_TOKEN_INVALID;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ notify_register_check("com.apple.springboard.lockstate", &token); });
    uint64_t state = 0;
    notify_get_state(token, &state);
    return state != 0;
}

- (void)refresh {
    BOOL hidden = WDNumber(@"hidden", 0) != 0;
    BOOL on = WDEnabled() && !WDLocked() && !hidden;
    if (!on) [self close:NO];
    if (on && !_dock) {
        _dock = [WDDock new];
        __weak WDWindow *weakSelf = self;
        _dock.onPick = ^(NSString *app) { [weakSelf pick:app]; };
    }
    [_dock setVisible:on && (!_host || _minimized) animated:YES];
}

- (void)toggleHidden {
    if (WDLocked()) return;
    WDSetNumber(@"hidden", WDNumber(@"hidden", 0) == 0);
    [[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleMedium] impactOccurred];
    [self refresh];
}

- (void)pick:(NSString *)app {
    @try {
        if (_host && [app isEqualToString:_app]) {
            [self restore];
            return;
        }
        [self close:NO];
        _app = [app copy];
        [self open];
    } @catch (NSException *exception) {
        WDLog(@"Mở lỗi: %@", exception);
        [self close:NO];
        [self refresh];
    }
}

#pragma mark Cửa sổ

- (UIButton *)button:(NSString *)symbol label:(NSString *)label action:(SEL)action {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    [button setImage:[UIImage systemImageNamed:symbol withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:16 weight:UIImageSymbolWeightSemibold]] forState:UIControlStateNormal];
    button.accessibilityLabel = label;
    [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    return button;
}

- (void)buildWindow {
    _window = WDMakeWindow(UIWindowLevelStatusBar + 60);
    if (!_window) return;
    UIView *root = _window.rootViewController.view;
    _card = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 300, 400)];
    _card.backgroundColor = [UIColor colorWithWhite:0.09 alpha:1];
    _card.layer.cornerRadius = 20;
    _card.layer.cornerCurve = kCACornerCurveContinuous;
    _card.clipsToBounds = YES;
    [root addSubview:_card];

    _clip = [UIView new];
    _clip.clipsToBounds = YES;
    _clip.backgroundColor = UIColor.whiteColor;
    [_card addSubview:_clip];
    _canvas = [UIView new];
    _canvas.layer.anchorPoint = CGPointZero;
    [_clip addSubview:_canvas];
    _spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleLarge];
    _spinner.color = UIColor.darkGrayColor;
    [_clip addSubview:_spinner];
    _message = [UILabel new];
    _message.numberOfLines = 0;
    _message.textAlignment = NSTextAlignmentCenter;
    _message.font = [UIFont systemFontOfSize:15];
    _message.textColor = UIColor.darkGrayColor;
    [_clip addSubview:_message];

    _bar = [WDBar new];
    [_bar addGestureRecognizer:[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(windowDragged:)]];
    _title = [UILabel new];
    _title.textColor = UIColor.grayColor;      // khác trắng và đen để lần đầu updateTint chắc chắn tô màu
    _title.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
    [_bar addSubview:_title];
    _grip = [UIView new];
    _grip.backgroundColor = [UIColor colorWithWhite:0.5 alpha:1];
    _grip.layer.cornerRadius = 2;
    [_bar addSubview:_grip];
    _buttons = @[
        [self button:@"minus" label:@"Thu gọn" action:@selector(minimize)],
        [self button:@"arrow.up.left.and.arrow.down.right" label:@"Đổi đầy màn hoặc nửa màn" action:@selector(resize)],
        [self button:@"xmark" label:@"Đóng" action:@selector(closeTapped)],
    ];
    for (UIButton *button in _buttons) [_bar addSubview:button];
    [_card addSubview:_bar];
}

// Phần trống dành cho tai thỏ/Dynamic Island, trong khung thì không cần.
- (CGFloat)crop {
    CGFloat top = 0;
    for (UIWindow *window in _window.windowScene.windows) if (window != _window) top = MAX(top, window.safeAreaInsets.top);
    return MAX(0, MIN(top, 62) - 10);      // chỉ dùng khi nửa màn
}

- (CGFloat)halfHeight { return round(UIScreen.mainScreen.bounds.size.height * 0.5); }

- (CGFloat)halfTop {
    CGFloat screen = UIScreen.mainScreen.bounds.size.height;
    return MIN(MAX(round(screen * _top), 54), screen - self.halfHeight - 8);
}

// Nửa màn: app được cấp đúng chỗ đang thấy nên chữ to bình thường.
// Đầy màn (và lúc đang gõ): app dùng cả màn hình như mở bình thường, nút nằm hai bên Dynamic Island.
- (void)layout {
    CGSize screen = UIScreen.mainScreen.bounds.size;
    BOOL full = self.full;
    CGFloat crop = full ? 0 : self.crop, bar = full ? 0 : kBar;
    CGFloat height = full ? screen.height : self.halfHeight, shown = height - bar;
    // 22: bớt phần trống dành cho vạch vuốt ở đáy, khung giữa màn hình không cần.
    CGSize app = CGSizeMake(screen.width, full ? screen.height : shown + crop + 22);
    _window.frame = CGRectMake(0, full ? 0 : self.halfTop, screen.width, height);
    _card.frame = CGRectMake(0, 0, screen.width, height);
    _card.layer.cornerRadius = full ? 0 : 20;
    _clip.frame = CGRectMake(0, bar, screen.width, shown);
    _canvas.bounds = CGRectMake(0, 0, app.width, app.height);
    _canvas.layer.position = CGPointMake(0, -crop);
    for (UIView *view in _canvas.subviews) view.frame = [self frameFor:view];
    _spinner.center = CGPointMake(screen.width / 2, shown / 2);
    _message.frame = CGRectInset(_clip.bounds, 24, 16);

    _bar.onlyButtons = full;
    _grip.hidden = full;
    if (full) {
        // Dynamic Island rộng khoảng 126, nằm giữa.
        CGFloat side = screen.width / 2 + 70, step = (screen.width - 24 - side) / 3;
        _bar.frame = CGRectMake(0, 8, screen.width, 44);
        _title.frame = CGRectMake(40, 0, screen.width / 2 - 70 - 40, 44);
        for (NSUInteger i = 0; i < 3; i++) _buttons[i].frame = CGRectMake(side + step * i, 0, step, 44);
    } else {
        _bar.frame = CGRectMake(0, 0, screen.width, kBar);
        _title.frame = CGRectMake(16, 0, 160, kBar);
        _grip.frame = CGRectMake(screen.width / 2 - 19, 5, 38, 4);
        for (NSUInteger i = 0; i < 3; i++) _buttons[i].frame = CGRectMake(screen.width - 134 + 44 * i, 0, 44, kBar);
    }
    [self updateTint];
    _host.size = app;
}

- (BOOL)full { return _big || _typing; }

// Đầy màn thì nền là màu của chính app, nên màu nút phải theo app.
- (void)updateTint {
    BOOL light = !self.full || (_host.appView && _host.wantsLightIcons);
    UIColor *color = light ? UIColor.whiteColor : UIColor.blackColor;
    if ([_title.textColor isEqual:color]) return;
    _title.textColor = color;
    for (UIButton *button in _buttons) button.tintColor = color;
}

// Bàn phím vẽ theo cả màn hình, không theo cỡ của app.
- (CGRect)frameFor:(UIView *)view {
    CGSize screen = UIScreen.mainScreen.bounds.size;
    if (view == _host.keyboardView) return CGRectMake(0, _canvas.bounds.size.height - screen.height, screen.width, screen.height);
    return _canvas.bounds;
}

- (void)animateLayout {
    [UIView animateWithDuration:0.28 delay:0 options:UIViewAnimationOptionCurveEaseOut | UIViewAnimationOptionBeginFromCurrentState animations:^{ [self layout]; } completion:nil];
}

- (void)open {
    if (_host) return;
    NSString *front = WDFrontmostApp();
    if (!_window) [self buildWindow];
    if (!_window) {
        WDLog(@"Chưa có scene để tạo cửa sổ");
        return;
    }
    NSString *name = WDAppName(_app) ?: _app;
    _big = WDNumber(@"openSize", 0) == 0;
    _title.text = name;
    _message.text = nil;
    [self layout];
    if ([front isEqualToString:_app]) {
        // App đang toàn màn hình thì không thể cùng lúc nằm trong khung.
        [self showMessage:[NSString stringWithFormat:@"%@ đang mở toàn màn hình.\n\nBạn sang app khác hoặc về màn hình chính rồi mở lại cửa sổ này.", name]];
        return;
    }
    _behind = front;
    _moved = 0;
    WDLog(@"Mở %@, app phía sau: %@", _app, front ?: @"màn hình chính");
    [NSData.data writeToFile:kMarker atomically:YES];
    [_spinner startAnimating];
    [self showWindow];

    WDHost *host = [[WDHost alloc] initWithBundleID:_app];
    _host = host;
    [self layout];      // báo cỡ khung cho app
    _minimized = NO;
    __weak WDWindow *weakSelf = self;
    host.onChange = ^{ [weakSelf mount]; };
    host.onEnd = ^(NSString *reason) { [weakSelf hostEnded:reason]; };
    _frontTimer = [NSTimer scheduledTimerWithTimeInterval:0.35 target:self selector:@selector(watchFront) userInfo:nil repeats:YES];
    [self refresh];
    [host start];
}

- (void)showWindow {
    UIWindow *key = _window.windowScene.keyWindow;
    if (key != _window) _previousKey = key;
    _window.hidden = NO;
    [_window makeKeyAndVisible];
}

- (void)hideWindow {
    _window.hidden = YES;
    if (_window.isKeyWindow || !_window.windowScene.keyWindow) [_previousKey makeKeyWindow];
}

- (void)showMessage:(NSString *)text {
    [_spinner stopAnimating];
    _message.text = text;
    [self showWindow];
}

- (void)mount {
    UIView *app = _host.appView, *keyboard = _host.keyboardView;
    [_spinner stopAnimating];
    for (UIView *view in _canvas.subviews.copy) if (view != app && view != keyboard) [view removeFromSuperview];
    for (UIView *view in @[app ?: (id)NSNull.null, keyboard ?: (id)NSNull.null]) {
        if (![view isKindOfClass:UIView.class]) continue;
        view.frame = [self frameFor:view];
        if (view.superview != _canvas) [_canvas addSubview:view];
    }
    if (keyboard) [_canvas bringSubviewToFront:keyboard];
    [self updateTint];
    [self makeRoomForKeyboard:keyboard != nil];
    WDLog(@"Đã đặt vào khung: app=%d, bàn phím=%d, cỡ khung=%@", app != nil, keyboard != nil, NSStringFromCGSize(_clip.bounds.size));
}

// Bàn phím cao gần nửa màn: khung nở ra để vẫn thấy tin nhắn, gõ xong về lại nửa màn.
- (void)makeRoomForKeyboard:(BOOL)typing {
    if (typing) {
        if (_typing) return;
        _typing = YES;
        [self animateLayout];
        return;
    }
    if (!_typing) return;
    // Đổi ô nhập hoặc đổi cỡ làm bàn phím mất trong chốc lát, đợi chắc chắn rồi mới thu lại.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.35 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (!self->_typing || !self->_host || self->_host.keyboardView) return;
        self->_typing = NO;
        [self animateLayout];
    });
}

- (void)hostEnded:(NSString *)reason {
    [self cleanUp];
    [self showMessage:reason];
    [self refresh];
}

// Người dùng mở chính app đó toàn màn hình trong lúc cửa sổ đang mở: nhường lại ngay.
- (void)watchFront {
    if (!_host) return;
    NSString *front = WDFrontmostApp();
    if ([front isEqualToString:_app]) {
        WDLog(@"App được mở toàn màn hình, đóng cửa sổ");
        [self close:YES];
        [self refresh];
        return;
    }
    if (_minimized) return;
    [self updateTint];
    // Khung che hết màn hình mà người dùng vuốt về màn hình chính hoặc mở app khác: thu gọn để thấy được.
    if (front == _behind || [front isEqualToString:_behind]) {
        _moved = 0;
    } else if (!_big) {
        _behind = front;
    } else if (++_moved >= 2) {
        WDLog(@"App phía sau đổi từ %@ sang %@, thu gọn", _behind, front);
        _behind = front;
        [self minimize];
    }
}

- (void)cleanUp {
    [_frontTimer invalidate];
    _frontTimer = nil;
    _host.onChange = nil;
    _host.onEnd = nil;
    _host = nil;
    _minimized = NO;
    _typing = NO;
    for (UIView *view in _canvas.subviews.copy) [view removeFromSuperview];
    [NSFileManager.defaultManager removeItemAtPath:kMarker error:nil];
}

- (void)close:(BOOL)keepApp {
    WDHost *host = _host;
    [self cleanUp];
    [host stopKeepingApp:keepApp];
    if (_window && !_window.hidden) [self hideWindow];
}

- (void)closeTapped {
    [self close:NO];
    [self refresh];
}

- (void)minimize {
    if (!_host) {
        [self closeTapped];
        return;
    }
    WDLog(@"Thu gọn");
    _minimized = YES;
    [_host takeKeyboard:NO];
    [self hideWindow];
    [self refresh];
}

- (void)restore {
    WDLog(@"Mở lại từ thu gọn");
    _behind = WDFrontmostApp();
    _moved = 0;
    _minimized = NO;
    [self showWindow];
    [_host takeKeyboard:YES];
    [self refresh];
}

- (void)resize {
    _big = !_big;
    [self animateLayout];
}

// Nửa màn: kéo thanh tiêu đề để đưa khung lên xuống.
- (void)windowDragged:(UIPanGestureRecognizer *)pan {
    if (_typing || _big) return;
    CGFloat y = [_window convertPoint:[pan locationInView:_window] toCoordinateSpace:UIScreen.mainScreen.coordinateSpace].y;
    if (pan.state == UIGestureRecognizerStateBegan) {
        _dragFrom = y;
        _dragTop = _window.frame.origin.y;
    }
    _top = (_dragTop + y - _dragFrom) / UIScreen.mainScreen.bounds.size.height;
    CGRect frame = _window.frame;
    frame.origin.y = self.halfTop;
    _window.frame = frame;
    if (pan.state != UIGestureRecognizerStateEnded) return;
    _top = frame.origin.y / UIScreen.mainScreen.bounds.size.height;
    WDSetNumber(@"top", _top);
}

@end
