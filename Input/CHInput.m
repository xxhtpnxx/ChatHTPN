// Chạy trong mọi app: khi bong bóng cần gõ chữ mà app này đang mở, hiện một thanh nhập ngay trong app.
// iOS giao bàn phím cho app phía trước nên ô nhập nằm ở SpringBoard không gọi được bàn phím.
#import <UIKit/UIKit.h>
#import <notify.h>
#import "../CHFaceFile.h"

@interface CHInputWindow : UIWindow
@property (nonatomic, weak) UIView *bar;
@end

@implementation CHInputWindow
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *hit = [super hitTest:point withEvent:event];
    return [hit isDescendantOfView:self.bar] ? hit : nil;
}
@end

@interface CHInput : NSObject <UITextFieldDelegate>
@end

static const CGFloat kBar = 58;

static UIColor *CHInputColor(NSDictionary *request, NSString *key) {
    unsigned rgb = [request[key] isKindOfClass:NSNumber.class] ? [request[key] unsignedIntValue] : 0x808080;
    return [UIColor colorWithRed:(rgb >> 16 & 255) / 255.0 green:(rgb >> 8 & 255) / 255.0 blue:(rgb & 255) / 255.0 alpha:1];
}

@implementation CHInput {
    CHInputWindow *_window;
    UIView *_bar;
    UITextField *_field;
    UIButton *_send;
    NSString *_request;
    CGFloat _top;
    int _heightToken;
    __weak UIWindow *_previousKey;
    __weak UIResponder *_previousResponder;
}

+ (instancetype)shared {
    static CHInput *shared;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ shared = [CHInput new]; });
    return shared;
}

- (instancetype)init {
    if ((self = [super init])) {
        notify_register_check(CH_INPUT_HEIGHT, &_heightToken);
        NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
        [center addObserver:self selector:@selector(keyboardMoved:) name:UIKeyboardWillChangeFrameNotification object:nil];
        [center addObserver:self selector:@selector(keyboardHidden:) name:UIKeyboardWillHideNotification object:nil];
        [center addObserver:self selector:@selector(close) name:UIApplicationWillResignActiveNotification object:nil];
    }
    return self;
}

// Báo cho bong bóng biết phần dưới màn hình bị chiếm bao nhiêu điểm. 0 là đã đóng.
- (void)report:(CGFloat)height {
    notify_set_state(_heightToken, (uint64_t)MAX(0, ceil(height)));
    notify_post(CH_INPUT_HEIGHT);
}

static UIResponder *CHFindResponder(UIView *view) {
    if (view.isFirstResponder) return view;
    for (UIView *sub in view.subviews) {
        UIResponder *found = CHFindResponder(sub);
        if (found) return found;
    }
    return nil;
}

- (void)requested {
    if (UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return;
    NSDictionary *request = CHReadJSON([kCHFolder stringByAppendingPathComponent:@"nhap.json"]);
    if (![request[@"app"] isEqual:NSBundle.mainBundle.bundleIdentifier] || ![request[@"id"] isKindOfClass:NSString.class]) return;
    if (![request[@"t"] isKindOfClass:NSNumber.class] || fabs(NSDate.date.timeIntervalSince1970 - [request[@"t"] doubleValue]) > 4) return;
    // Không ghi được vào thư mục chung thì chữ gõ ra không gửi đi được, để bong bóng tự lo.
    NSString *probe = [kCHFolder stringByAppendingPathComponent:@"thu"];
    if (![NSData.data writeToFile:probe atomically:NO]) return;
    [NSFileManager.defaultManager removeItemAtPath:probe error:nil];

    if (!_window && ![self build]) return;
    _request = request[@"id"];
    _window.overrideUserInterfaceStyle = [request[@"dark"] boolValue] ? UIUserInterfaceStyleDark : UIUserInterfaceStyleLight;
    _bar.backgroundColor = CHInputColor(request, @"card");
    _field.backgroundColor = CHInputColor(request, @"field");
    _field.textColor = CHInputColor(request, @"text");
    _field.tintColor = _send.backgroundColor = CHInputColor(request, @"accent");
    _field.keyboardAppearance = [request[@"dark"] boolValue] ? UIKeyboardAppearanceDark : UIKeyboardAppearanceLight;
    NSString *title = [request[@"title"] isKindOfClass:NSString.class] ? request[@"title"] : @"";
    _field.attributedPlaceholder = [[NSAttributedString alloc] initWithString:[@"Nhắn " stringByAppendingString:title]
                                                                   attributes:@{NSForegroundColorAttributeName: CHInputColor(request, @"sub")}];
    _field.text = [request[@"draft"] isKindOfClass:NSString.class] ? request[@"draft"] : nil;
    if (!_field.isFirstResponder) {
        [_window makeKeyWindow];
        [_field becomeFirstResponder];
    }
    // Bàn phím đã mở sẵn thì có thể không có thông báo đổi khung, nên báo lại vị trí hiện tại.
    [self place];
}

- (BOOL)build {
    UIWindowScene *scene = nil;
    for (UIScene *item in UIApplication.sharedApplication.connectedScenes) {
        if ([item isKindOfClass:UIWindowScene.class] && item.activationState == UISceneActivationStateForegroundActive) scene = (UIWindowScene *)item;
    }
    if (!scene) return NO;
    _previousKey = nil;
    _previousResponder = nil;
    for (UIWindow *window in scene.windows) if (window.isKeyWindow) _previousKey = window;
    if (_previousKey) _previousResponder = CHFindResponder(_previousKey);

    _window = [[CHInputWindow alloc] initWithWindowScene:scene];
    _window.windowLevel = UIWindowLevelAlert + 1;
    _window.backgroundColor = UIColor.clearColor;
    _window.rootViewController = [UIViewController new];
    _window.rootViewController.view.backgroundColor = UIColor.clearColor;
    _bar = [UIView new];
    _bar.layer.cornerRadius = 20;
    _bar.layer.cornerCurve = kCACornerCurveContinuous;
    _window.bar = _bar;
    _field = [UITextField new];
    _field.layer.cornerRadius = 20;
    _field.leftView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 16, 1)];
    _field.leftViewMode = UITextFieldViewModeAlways;
    _field.returnKeyType = UIReturnKeySend;
    _field.delegate = self;
    _send = [UIButton buttonWithType:UIButtonTypeSystem];
    [_send setImage:[UIImage systemImageNamed:@"arrow.up" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:18 weight:UIImageSymbolWeightMedium]]
           forState:UIControlStateNormal];
    _send.tintColor = UIColor.whiteColor;
    _send.layer.cornerRadius = 20;
    _send.accessibilityLabel = @"Gửi";
    [_send addTarget:self action:@selector(send) forControlEvents:UIControlEventTouchUpInside];
    [_bar addSubview:_field];
    [_bar addSubview:_send];
    [_window.rootViewController.view addSubview:_bar];
    _top = 0;
    _window.hidden = NO;
    return YES;
}

- (void)place {
    if (!_window || _top <= 0) return;
    CGRect screen = _window.bounds;
    _bar.frame = CGRectMake(8, _top - kBar - 2, screen.size.width - 16, kBar);
    _field.frame = CGRectMake(10, 9, _bar.bounds.size.width - 68, 40);
    _send.frame = CGRectMake(_bar.bounds.size.width - 50, 9, 40, 40);
    [self report:screen.size.height - _top + kBar + 2];
}

- (void)keyboardMoved:(NSNotification *)note {
    if (!_window || !_field.isFirstResponder) return;
    CGRect frame = [note.userInfo[UIKeyboardFrameEndUserInfoKey] CGRectValue];
    CGFloat height = _window.bounds.size.height;
    if (frame.size.height < 1 || frame.origin.y >= height - 1) return;      // đang hạ xuống, để keyboardHidden lo
    _top = frame.origin.y;
    [UIView animateWithDuration:[note.userInfo[UIKeyboardAnimationDurationUserInfoKey] doubleValue] animations:^{ [self place]; }];
}

- (void)keyboardHidden:(NSNotification *)note {
    if (!_window || _top <= 0) return;
    // Có lúc bàn phím ẩn rồi hiện lại ngay khi đổi ô nhập.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.35 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (self->_window && !self->_field.isFirstResponder) [self close];
    });
}

- (BOOL)textFieldShouldReturn:(UITextField *)field {
    [self send];
    return NO;
}

- (void)send {
    NSString *text = [_field.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (text.length == 0 || !_request) return;
    // Ghi không được thì giữ nguyên chữ trong ô.
    if (!CHWriteJSON(@{@"id": _request, @"text": text}, [kCHFolder stringByAppendingPathComponent:@"gui.json"])) return;
    _field.text = nil;
    notify_post(CH_INPUT_SEND);
}

- (void)close {
    if (!_window) return;
    UIWindow *key = _previousKey;
    UIResponder *responder = _previousResponder;
    CHInputWindow *window = _window;
    _window = nil;
    _request = nil;
    [_field resignFirstResponder];
    window.hidden = YES;
    window.rootViewController = nil;
    [key makeKeyWindow];
    if (UIApplication.sharedApplication.applicationState == UIApplicationStateActive && responder.canBecomeFirstResponder) [responder becomeFirstResponder];
    [self report:0];
}

@end

__attribute__((constructor)) static void CHInputInit(void) {
    @autoreleasepool {
        NSBundle *bundle = NSBundle.mainBundle;
        if ([bundle.bundleIdentifier isEqualToString:@"com.apple.springboard"] || ![bundle.bundlePath hasSuffix:@".app"]) return;
        int token;
        notify_register_dispatch(CH_INPUT_OPEN, &token, dispatch_get_main_queue(), ^(int t) {
            @try { [CHInput.shared requested]; } @catch (NSException *exception) { NSLog(@"[ChatHTPN] %@", exception); }
        });
        notify_register_dispatch(CH_INPUT_CLOSE, &token, dispatch_get_main_queue(), ^(int t) { [CHInput.shared close]; });
    }
}
