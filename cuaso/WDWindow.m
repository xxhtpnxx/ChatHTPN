#import "WDWindow.h"
#import "WDHost.h"
#import "WDUtil.h"
#import <notify.h>
#import <objc/message.h>

static NSString *const kZalo = @"vn.com.vng.zingalo";
// Còn file này lúc SpringBoard khởi động nghĩa là lần trước sập khi cửa sổ đang mở.
static NSString *const kMarker = @"/var/mobile/Library/Preferences/ChatHTPNCuaSo.dang-mo";
static const CGFloat kBar = 42;

@interface WDRoot : UIViewController
@end
@implementation WDRoot
- (UIInterfaceOrientationMask)supportedInterfaceOrientations { return UIInterfaceOrientationMaskPortrait; }
@end

@implementation WDWindow {
    UIWindow *_bubbleWindow, *_window;
    __weak UIWindow *_previousKey;
    UIView *_card, *_clip, *_canvas;
    UILabel *_message;
    UIActivityIndicatorView *_spinner;
    WDHost *_host;
    CGPoint _bubbleGrab;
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

- (UIWindow *)makeWindow:(UIWindowLevel)level {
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

static BOOL WDLocked(void) {
    static int token = NOTIFY_TOKEN_INVALID;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ notify_register_check("com.apple.springboard.lockstate", &token); });
    uint64_t state = 0;
    notify_get_state(token, &state);
    return state != 0;
}

- (void)refresh {
    BOOL on = WDEnabled(), locked = WDLocked();
    if (!on || locked) [self close:NO];
    if (on && !_bubbleWindow) [self buildBubble];
    _bubbleWindow.hidden = !on || locked || (_host && !_minimized);
}

#pragma mark Bong bóng

- (void)buildBubble {
    _bubbleWindow = [self makeWindow:UIWindowLevelStatusBar + 58];
    if (!_bubbleWindow) return;
    _bubbleWindow.frame = CGRectMake(6, UIScreen.mainScreen.bounds.size.height * 0.42, 56, 56);
    UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
    button.frame = CGRectMake(0, 0, 56, 56);
    button.backgroundColor = UIColor.whiteColor;
    button.layer.cornerRadius = 28;
    button.layer.borderWidth = 2.5;
    button.layer.borderColor = UIColor.systemOrangeColor.CGColor;       // khác màu với bong bóng của ChatHTPN
    button.clipsToBounds = YES;
    SEL icon = NSSelectorFromString(@"_applicationIconImageForBundleIdentifier:format:scale:");
    UIImage *image = [UIImage respondsToSelector:icon] ? ((UIImage *(*)(id, SEL, id, int, CGFloat))objc_msgSend)(UIImage.class, icon, kZalo, 2, UIScreen.mainScreen.scale) : nil;
    UIImageView *picture = [[UIImageView alloc] initWithFrame:CGRectMake(11, 11, 34, 34)];
    picture.image = image ?: [UIImage systemImageNamed:@"macwindow"];
    picture.contentMode = UIViewContentModeScaleAspectFit;
    [button addSubview:picture];
    button.accessibilityLabel = @"Mở Zalo trong cửa sổ nổi";
    [button addTarget:self action:@selector(bubbleTapped) forControlEvents:UIControlEventTouchUpInside];
    [button addGestureRecognizer:[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(bubbleDragged:)]];
    [button addGestureRecognizer:[[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(bubbleHeld:)]];
    [_bubbleWindow.rootViewController.view addSubview:button];
}

- (void)bubbleDragged:(UIPanGestureRecognizer *)pan {
    CGPoint touch = [pan locationInView:_bubbleWindow];
    CGRect frame = _bubbleWindow.frame, screen = UIScreen.mainScreen.bounds;
    if (pan.state == UIGestureRecognizerStateBegan) _bubbleGrab = touch;
    frame.origin.x += touch.x - _bubbleGrab.x;
    frame.origin.y += touch.y - _bubbleGrab.y;
    if (pan.state >= UIGestureRecognizerStateEnded) {
        frame.origin.x = CGRectGetMidX(frame) < screen.size.width / 2 ? 6 : screen.size.width - 62;
        frame.origin.y = MIN(MAX(frame.origin.y, 60), screen.size.height - 110);
        [UIView animateWithDuration:0.25 animations:^{ self->_bubbleWindow.frame = frame; }];
    } else {
        _bubbleWindow.frame = frame;
    }
}

- (void)bubbleHeld:(UILongPressGestureRecognizer *)press {
    if (press.state != UIGestureRecognizerStateBegan) return;
    UIPasteboard.generalPasteboard.string = WDLogText() ?: @"Chưa có nhật ký";
    [[UINotificationFeedbackGenerator new] notificationOccurred:UINotificationFeedbackTypeSuccess];
}

- (void)bubbleTapped {
    @try {
        if (_minimized && _host) [self restore];
        else [self open];
    } @catch (NSException *exception) {
        WDLog(@"Mở lỗi: %@", exception);
        [self close:NO];
    }
}

#pragma mark Cửa sổ

- (UIButton *)button:(NSString *)symbol label:(NSString *)label action:(SEL)action x:(CGFloat)x {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    [button setImage:[UIImage systemImageNamed:symbol withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:16 weight:UIImageSymbolWeightSemibold]] forState:UIControlStateNormal];
    button.tintColor = UIColor.whiteColor;
    button.accessibilityLabel = label;
    button.frame = CGRectMake(x, 0, 44, kBar);
    button.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
    [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    return button;
}

- (void)buildWindow {
    _window = [self makeWindow:UIWindowLevelStatusBar + 60];
    UIView *root = _window.rootViewController.view;
    _card = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 300, 400)];
    _card.backgroundColor = [UIColor colorWithWhite:0.09 alpha:1];
    _card.layer.cornerRadius = 20;
    _card.layer.cornerCurve = kCACornerCurveContinuous;
    _card.clipsToBounds = YES;
    [root addSubview:_card];

    UIView *bar = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 300, kBar)];
    bar.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    [bar addGestureRecognizer:[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(windowDragged:)]];
    UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(16, 0, 70, kBar)];
    title.text = @"Zalo";
    title.textColor = UIColor.whiteColor;
    title.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
    [bar addSubview:title];
    [bar addSubview:[self button:@"minus" label:@"Thu gọn" action:@selector(minimize) x:300 - 134]];
    [bar addSubview:[self button:@"arrow.up.left.and.arrow.down.right" label:@"Phóng to hoặc về nửa màn" action:@selector(resize) x:300 - 90]];
    [bar addSubview:[self button:@"xmark" label:@"Đóng" action:@selector(closeTapped) x:300 - 46]];
    UIView *grip = [[UIView alloc] initWithFrame:CGRectMake(131, 5, 38, 4)];
    grip.backgroundColor = [UIColor colorWithWhite:0.5 alpha:1];
    grip.layer.cornerRadius = 2;
    grip.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin;
    [bar addSubview:grip];
    [_card addSubview:bar];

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
}

// Phần trống dành cho tai thỏ/Dynamic Island, trong khung thì không cần.
- (CGFloat)crop {
    CGFloat top = 0;
    for (UIWindow *window in _window.windowScene.windows) if (window != _window && window != _bubbleWindow) top = MAX(top, window.safeAreaInsets.top);
    return MAX(0, MIN(top, 62) - 10);
}

- (CGFloat)halfHeight { return round(UIScreen.mainScreen.bounds.size.height * 0.5); }

- (CGFloat)halfTop {
    CGFloat screen = UIScreen.mainScreen.bounds.size.height;
    return MIN(MAX(round(screen * _top), 54), screen - self.halfHeight - 8);
}

// Nửa màn: app được cấp đúng chỗ đang thấy nên chữ to bình thường.
// Đang gõ hoặc phóng to: app dùng cả màn hình như thường để bàn phím nằm đúng chỗ, chỉ ép thấp lại khoảng 5% cho thanh tiêu đề.
- (void)layout {
    CGSize screen = UIScreen.mainScreen.bounds.size;
    CGFloat crop = self.crop;
    BOOL tall = _big || _typing;
    CGFloat top = tall ? 50 : self.halfTop;
    CGFloat height = tall ? screen.height - top : self.halfHeight;
    CGFloat shown = height - kBar;
    // 22: bớt phần trống dành cho vạch vuốt ở đáy, khung giữa màn hình không cần.
    CGSize app = CGSizeMake(screen.width, tall ? screen.height : shown + crop + 22);
    CGFloat squeeze = tall ? shown / (app.height - crop) : 1;
    _window.frame = CGRectMake(0, top, screen.width, height);
    _card.frame = CGRectMake(0, 0, screen.width, height);
    _card.layer.maskedCorners = kCALayerMinXMinYCorner | kCALayerMaxXMinYCorner | (tall ? 0 : kCALayerMinXMaxYCorner | kCALayerMaxXMaxYCorner);
    _clip.frame = CGRectMake(0, kBar, screen.width, shown);
    _canvas.transform = CGAffineTransformIdentity;
    _canvas.bounds = CGRectMake(0, 0, app.width, app.height);
    _canvas.layer.position = CGPointMake(0, -crop * squeeze);
    _canvas.transform = CGAffineTransformMakeScale(1, squeeze);
    for (UIView *view in _canvas.subviews) view.frame = [self frameFor:view];
    _spinner.center = CGPointMake(screen.width / 2, shown / 2);
    _message.frame = CGRectInset(_clip.bounds, 24, 16);
    _host.size = app;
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
    _message.text = nil;
    [self layout];
    if ([front isEqualToString:kZalo]) {
        // App đang toàn màn hình thì không thể cùng lúc nằm trong khung.
        [self showMessage:@"Zalo đang mở toàn màn hình.\n\nBạn sang app khác hoặc về màn hình chính rồi mở lại cửa sổ này."];
        return;
    }
    WDLog(@"Mở cửa sổ, app phía sau: %@", front ?: @"màn hình chính");
    [NSData.data writeToFile:kMarker atomically:YES];
    [_spinner startAnimating];
    [self showWindow];

    WDHost *host = [[WDHost alloc] initWithBundleID:kZalo];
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

// Người dùng mở Zalo toàn màn hình trong lúc cửa sổ đang mở: nhường lại ngay.
- (void)watchFront {
    if (!_host || ![WDFrontmostApp() isEqualToString:kZalo]) return;
    WDLog(@"Zalo được mở toàn màn hình, đóng cửa sổ");
    [self close:YES];
    [self refresh];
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
    _minimized = NO;
    [self showWindow];
    [_host takeKeyboard:YES];
    [self refresh];
}

- (void)resize {
    _big = !_big;
    [self animateLayout];
}

// Kéo thanh tiêu đề để đưa khung lên xuống. Đang phóng to mà kéo xuống thì về nửa màn.
- (void)windowDragged:(UIPanGestureRecognizer *)pan {
    if (_typing) return;
    CGFloat y = [_window convertPoint:[pan locationInView:_window] toCoordinateSpace:UIScreen.mainScreen.coordinateSpace].y;
    if (pan.state == UIGestureRecognizerStateBegan) {
        _dragFrom = y;
        _dragTop = _window.frame.origin.y;
    }
    if (_big) {
        if (pan.state != UIGestureRecognizerStateEnded || y - _dragFrom < 60) return;
        _big = NO;
        [self animateLayout];
        return;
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
