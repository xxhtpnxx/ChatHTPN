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
    CGPoint _origin, _grab, _bubbleGrab;
    int _size;                  // 0 nhỏ, 1 vừa, 2 to
    BOOL _placed, _minimized;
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
        _size = 1;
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
    _card.layer.borderWidth = 1;
    _card.layer.borderColor = [UIColor colorWithWhite:0.35 alpha:1].CGColor;
    _card.clipsToBounds = YES;
    [root addSubview:_card];

    UIView *bar = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 300, kBar)];
    bar.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    [bar addGestureRecognizer:[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(windowDragged:)]];
    UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(16, 0, 120, kBar)];
    title.text = @"Zalo (thử)";
    title.textColor = UIColor.whiteColor;
    title.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
    [bar addSubview:title];
    [bar addSubview:[self button:@"minus" label:@"Thu gọn" action:@selector(minimize) x:300 - 136]];
    [bar addSubview:[self button:@"arrow.up.left.and.arrow.down.right" label:@"Đổi cỡ" action:@selector(resize) x:300 - 92]];
    [bar addSubview:[self button:@"xmark" label:@"Đóng" action:@selector(closeTapped) x:300 - 48]];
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

// App luôn nghĩ mình đang toàn màn hình, khung chỉ thu nhỏ hình lại. Cửa sổ chỉ to bằng khung nên chỗ khác vẫn bấm được.
- (void)layout {
    CGSize screen = UIScreen.mainScreen.bounds.size;
    double widths[] = {0.6, 0.74, 0.88};
    CGFloat scale = MIN(widths[_size], (screen.height - 100 - kBar) / screen.height);
    CGSize size = CGSizeMake(round(screen.width * scale), round(screen.height * scale) + kBar);
    if (!_placed) {
        _placed = YES;
        _origin = CGPointMake((screen.width - size.width) / 2, MAX(56, (screen.height - size.height) / 2));
    }
    _origin.x = MIN(MAX(_origin.x, 60 - size.width), screen.width - 60);
    _origin.y = MIN(MAX(_origin.y, 50), screen.height - 90);
    _window.frame = CGRectMake(_origin.x, _origin.y, size.width, size.height);
    _card.frame = CGRectMake(0, 0, size.width, size.height);
    _clip.frame = CGRectMake(0, kBar, size.width, size.height - kBar);
    _canvas.transform = CGAffineTransformIdentity;
    _canvas.bounds = CGRectMake(0, 0, screen.width, screen.height);
    _canvas.layer.position = CGPointZero;
    _canvas.transform = CGAffineTransformMakeScale(scale, scale);
    _spinner.center = CGPointMake(size.width / 2, (size.height - kBar) / 2);
    _message.frame = CGRectInset(_clip.bounds, 24, 24);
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
        view.frame = _canvas.bounds;
        if (view.superview != _canvas) [_canvas addSubview:view];
    }
    if (keyboard) [_canvas bringSubviewToFront:keyboard];
    WDLog(@"Đã đặt vào khung: app=%d, bàn phím=%d, cỡ khung=%@", app != nil, keyboard != nil, NSStringFromCGSize(_clip.bounds.size));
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
    _size = (_size + 1) % 3;
    [UIView animateWithDuration:0.22 animations:^{ [self layout]; }];
}

- (void)windowDragged:(UIPanGestureRecognizer *)pan {
    CGPoint touch = [pan locationInView:_window];
    if (pan.state == UIGestureRecognizerStateBegan) _grab = touch;
    _origin.x += touch.x - _grab.x;
    _origin.y += touch.y - _grab.y;
    CGSize screen = UIScreen.mainScreen.bounds.size;
    _origin.x = MIN(MAX(_origin.x, 60 - _window.bounds.size.width), screen.width - 60);
    _origin.y = MIN(MAX(_origin.y, 50), screen.height - 90);
    CGRect frame = _window.frame;
    frame.origin = _origin;
    _window.frame = frame;
}

@end
