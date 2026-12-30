// Cách làm học từ mô tả của Slip (yxh41) và flyme-multitasking-ios (doimty), viết lại từ đầu:
// dùng lại FBScene mà app đang có, giữ nó ở trạng thái đang chạy, rồi lấy khung hiển thị từ uiPresentationManager.
#import "WDHost.h"
#import "WDUtil.h"
#import <objc/message.h>

#pragma mark - Giữ app không bị ngủ

static __weak id sKept;             // FBScene đang nằm trong cửa sổ nổi
static NSString *sKeptID;

static BOOL WDIsKept(id scene) {
    if (!scene) return NO;
    @synchronized (WDHost.class) {
        if (!sKeptID) return NO;
        if (scene == sKept) return YES;
        id identifier = WDGet(scene, @"identifier") ?: WDGet(scene, @"sceneIdentifier");
        return [identifier isKindOfClass:NSString.class] && [identifier isEqualToString:sKeptID];
    }
}

static void WDKeep(id scene) {
    id identifier = WDGet(scene, @"identifier");
    @synchronized (WDHost.class) {
        sKept = scene;
        sKeptID = [identifier isKindOfClass:NSString.class] ? [identifier copy] : nil;
    }
}

static void WDSetReasons(id settings, unsigned long long reasons) {
    SEL selector = NSSelectorFromString(@"setDeactivationReasons:");
    if ([settings respondsToSelector:selector]) ((void (*)(id, SEL, unsigned long long))objc_msgSend)(settings, selector, reasons);
}

static void WDStayAwake(id settings) {
    WDSetReasons(settings, 0);
    WDSetFlag(settings, @"setForeground:", YES);
    WDSetFlag(settings, @"setBackgrounded:", NO);
}

static void (*orig_reasons)(id, SEL, unsigned long long, id, id, id);
static void hook_reasons(id self, SEL _cmd, unsigned long long reasons, id scene, id settings, id reason) {
    if (WDIsKept(scene)) {
        // Chỉ sửa cài đặt, không đóng hay mở gì ở đây: đang ở giữa lúc SpringBoard cập nhật scene.
        WDStayAwake(settings);
        reasons = 0;
    }
    orig_reasons(self, _cmd, reasons, scene, settings, reason);
}

static void (*orig_amend)(id, SEL, id, id);
static void hook_amend(id self, SEL _cmd, id settings, id scene) {
    orig_amend(self, _cmd, settings, scene);
    if (WDIsKept(scene)) WDStayAwake(settings);
}

void WDInstallHooks(void) {
    const char *manager = "UIApplicationSceneDeactivationManager";
    WDHook(manager, @"_setDeactivationReasons:onScene:withSettings:reason:", 4, (IMP)hook_reasons, &orig_reasons);
    WDHook(manager, @"amendSceneSettings:forScene:", 2, (IMP)hook_amend, &orig_amend);
}

#pragma mark - Tìm và mở app

static id WDFindScene(NSString *bundleID) {
    id manager = WDGet((id)NSClassFromString(@"FBSceneManager"), @"sharedInstance");
    __block id best = nil;
    NSString *usual = [NSString stringWithFormat:@"sceneID:%@-default", bundleID];
    SEL each = NSSelectorFromString(@"enumerateScenesWithBlock:");
    if ([manager respondsToSelector:each]) {
        void (^block)(id, BOOL *) = ^(id scene, BOOL *stop) {
            NSString *identifier = WDGet(scene, @"identifier");
            if (![identifier isKindOfClass:NSString.class]) return;
            if ([identifier isEqualToString:usual]) {
                best = scene;
                *stop = YES;
            } else if (!best && [identifier hasPrefix:[NSString stringWithFormat:@"sceneID:%@-", bundleID]]) {
                best = scene;
            }
        };
        ((void (*)(id, SEL, id))objc_msgSend)(manager, each, block);
    }
    if (best) return best;
    id controller = WDGet((id)NSClassFromString(@"SBApplicationController"), @"sharedInstance");
    SEL find = NSSelectorFromString(@"applicationWithBundleIdentifier:");
    if (![controller respondsToSelector:find]) return nil;
    id app = ((id (*)(id, SEL, id))objc_msgSend)(controller, find, bundleID);
    return WDGet(app, @"mainScene");
}

static void WDLaunchInBackground(NSString *bundleID) {
    SEL launch = NSSelectorFromString(@"launchApplicationWithIdentifier:suspended:");
    UIApplication *springboard = UIApplication.sharedApplication;
    if ([springboard respondsToSelector:launch]) ((void (*)(id, SEL, id, BOOL))objc_msgSend)(springboard, launch, bundleID, YES);
    else WDLog(@"THIẾU: launchApplicationWithIdentifier:suspended:");
}

// foreground NO: trả app về nền như bình thường.
static BOOL WDUpdateScene(id scene, BOOL foreground, CGSize size) {
    id settings = [WDGet(scene, @"mutableSettings") mutableCopy] ?: [WDGet(scene, @"settings") mutableCopy];
    if (!settings) {
        WDLog(@"Không đọc được cài đặt của scene");
        return NO;
    }
    SEL frame = NSSelectorFromString(@"setFrame:");
    if ([settings respondsToSelector:frame]) ((void (*)(id, SEL, CGRect))objc_msgSend)(settings, frame, CGRectMake(0, 0, size.width, size.height));
    if (foreground) WDSetReasons(settings, 0);
    WDSetFlag(settings, @"setForeground:", foreground);
    WDSetFlag(settings, @"setBackgrounded:", !foreground);
    SEL full = NSSelectorFromString(@"updateSettings:withTransitionContext:completion:"), brief = NSSelectorFromString(@"updateSettings:withTransitionContext:");
    if ([scene respondsToSelector:full]) ((void (*)(id, SEL, id, id, id))objc_msgSend)(scene, full, settings, nil, nil);
    else if ([scene respondsToSelector:brief]) ((void (*)(id, SEL, id, id))objc_msgSend)(scene, brief, settings, nil);
    else {
        WDLog(@"THIẾU: updateSettings:withTransitionContext:");
        return NO;
    }
    return YES;
}

#pragma mark -

@implementation WDHost {
    id _scene, _presenter, _layers;
    BOOL _running, _watching;
    int _tries, _resizes;
    NSTimer *_timer;
    NSString *_keyboardMark;
}

- (instancetype)initWithBundleID:(NSString *)bundleID {
    if ((self = [super init])) {
        _bundleID = [bundleID copy];
        _size = UIScreen.mainScreen.bounds.size;
    }
    return self;
}

- (void)setSize:(CGSize)size {
    if (CGSizeEqualToSize(size, _size)) return;
    _size = size;
    _resizes = 0;
    if (!_running || !_appView) return;
    WDLog(@"Đổi cỡ app thành %@", NSStringFromCGSize(size));
    @try { WDUpdateScene(_scene, YES, size); } @catch (NSException *exception) { WDLog(@"Đổi cỡ lỗi: %@", exception); }
}

- (BOOL)wantsLightIcons {
    id settings = WDGet(_scene, @"clientSettings");
    SEL style = NSSelectorFromString(@"statusBarStyle");
    NSMethodSignature *signature = [settings respondsToSelector:style] ? [settings methodSignatureForSelector:style] : nil;
    NSInteger value = signature && signature.methodReturnType[0] == 'q' ? ((NSInteger (*)(id, SEL))objc_msgSend)(settings, style) : UIStatusBarStyleDefault;
    if (value == UIStatusBarStyleLightContent) return YES;
    if (value == UIStatusBarStyleDarkContent) return NO;
    return UIScreen.mainScreen.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
}

- (void)start {
    if (_running) return;
    _running = YES;
    _tries = 0;
    WDLog(@"Mở %@", _bundleID);
    _scene = WDFindScene(_bundleID);
    if (!_scene) {
        WDLog(@"App chưa có scene, mở ở nền");
        WDLaunchInBackground(_bundleID);
    }
    [self lookForScene];
}

- (void)after:(double)seconds run:(void (^)(void))block {
    __weak WDHost *weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(seconds * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        WDHost *host = weakSelf;
        if (!host || !host->_running) return;
        @try { block(); } @catch (NSException *exception) {
            WDLog(@"Lỗi: %@", exception);
            [host endWithReason:@"Gặp lỗi khi mở cửa sổ. Xem nhật ký."];
        }
    });
}

- (void)lookForScene {
    if (!_scene) _scene = WDFindScene(_bundleID);
    if (!_scene) {
        if (++_tries > 30) {
            [self endWithReason:[NSString stringWithFormat:@"%1$@ chưa sẵn sàng. Bạn mở %1$@ bình thường một lần, về màn hình chính rồi thử lại.", WDAppName(_bundleID)]];
            return;
        }
        [self after:0.2 run:^{ [self lookForScene]; }];
        return;
    }
    WDLog(@"Có scene %@ (%@), đang chạy=%d, hợp lệ=%d", WDGet(_scene, @"identifier"), [_scene class], WDFlag(WDGet(_scene, @"settings"), @"isForeground", NO), WDFlag(_scene, @"isValid", YES));
    WDKeep(_scene);
    if (!WDUpdateScene(_scene, YES, _size)) {
        [self endWithReason:@"iOS này không cho đổi trạng thái app."];
        return;
    }
    WDLog(@"Đã chuyển sang trạng thái đang chạy");
    WDCall(_scene, @"activate");
    [self watchLayers];
    _tries = 0;
    [self after:0.12 run:^{ [self present]; }];
}

- (void)present {
    id manager = WDGet(_scene, @"uiPresentationManager") ?: WDGet(_scene, @"presentationManager");
    SEL create = NSSelectorFromString(@"createPresenterWithIdentifier:");
    if (!_presenter && [manager respondsToSelector:create]) {
        _presenter = ((id (*)(id, SEL, id))objc_msgSend)(manager, create, @"com.htpn.chathtpncuaso");
        WDCall(_presenter, @"activate");
        WDLog(@"Bộ hiển thị %@ từ %@", [_presenter class], [manager class]);
    }
    UIView *view = WDGet(_presenter, @"presentationView");
    if (![view isKindOfClass:UIView.class]) {
        if (++_tries > 12) {
            WDLog(@"Không lấy được khung hiển thị, manager=%@", [manager class]);
            [self endWithReason:@"iOS này không đưa được màn hình app vào khung."];
            return;
        }
        [self after:0.12 run:^{ [self present]; }];
        return;
    }
    view.userInteractionEnabled = YES;
    _appView = view;
    WDLog(@"Có khung hiển thị %@, số lớp=%lu", [view class], (unsigned long)self.layers.count);
    [self readKeyboard];
    if (self.onChange) self.onChange();
    [self takeKeyboard:YES];
    _timer = [NSTimer scheduledTimerWithTimeInterval:0.5 target:self selector:@selector(check) userInfo:nil repeats:YES];
}

// iOS có thể vẫn đẩy app về nền bằng đường khác, hoặc app bị tắt hẳn.
- (void)check {
    if (!_running) return;
    if (!WDFlag(_scene, @"isValid", YES)) {
        [self endWithReason:[NSString stringWithFormat:@"%@ đã bị tắt.", WDAppName(_bundleID)]];
        return;
    }
    if (!WDFlag(WDGet(_scene, @"settings"), @"isForeground", YES)) {
        static int count;
        if (++count < 30) WDLog(@"App bị đẩy về nền, kéo lại");
        WDUpdateScene(_scene, YES, _size);
        return;
    }
    // SpringBoard hay đặt app về lại cỡ toàn màn hình.
    id settings = WDGet(_scene, @"settings");
    SEL frame = NSSelectorFromString(@"frame");
    if (![settings respondsToSelector:frame] || _resizes >= 10) return;
    CGSize now = ((CGRect (*)(id, SEL))objc_msgSend)(settings, frame).size;
    if (fabs(now.width - _size.width) < 1 && fabs(now.height - _size.height) < 1) return;
    _resizes++;
    WDLog(@"App đang ở cỡ %@, đặt lại %@", NSStringFromCGSize(now), NSStringFromCGSize(_size));
    WDUpdateScene(_scene, YES, _size);
}

#pragma mark Bàn phím

- (NSArray *)layers {
    id layers = WDGet(_layers, @"layers");
    if ([layers isKindOfClass:NSOrderedSet.class]) return [layers array];
    return [layers isKindOfClass:NSArray.class] ? layers : nil;
}

- (void)watchLayers {
    _layers = WDGet(_scene, @"layerManager");
    if (!_layers || ![_layers respondsToSelector:NSSelectorFromString(@"layers")]) {
        WDLog(@"THIẾU: layerManager, sẽ không biết khi nào có bàn phím");
        _layers = nil;
        return;
    }
    @try {
        [_layers addObserver:self forKeyPath:@"layers" options:0 context:NULL];
        _watching = YES;
    } @catch (NSException *exception) { WDLog(@"Không theo dõi được các lớp: %@", exception.reason); }
}

- (void)observeValueForKeyPath:(NSString *)path ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!self->_running || !self->_appView) return;
        @try {
            if ([self readKeyboard] && self.onChange) self.onChange();
        } @catch (NSException *exception) { WDLog(@"Đọc bàn phím lỗi: %@", exception); }
    });
}

// Bàn phím của app là một lớp riêng, phải dựng view cho nó. YES nếu vừa đổi.
- (BOOL)readKeyboard {
    id keyboard = nil;
    for (id layer in self.layers) if (WDFlag(layer, @"isKeyboardLayer", NO)) keyboard = layer;
    NSString *mark = keyboard ? [NSString stringWithFormat:@"%p", keyboard] : nil;
    if (mark == _keyboardMark || [mark isEqualToString:_keyboardMark]) return NO;
    _keyboardMark = mark;
    _keyboardView = nil;
    if (keyboard) {
        Class hostClass = NSClassFromString(@"_UIKeyboardLayerHostView");
        SEL init = NSSelectorFromString(@"initWithKeyboardLayer:owningScene:");
        if ([hostClass instancesRespondToSelector:init]) _keyboardView = ((id (*)(id, SEL, id, id))objc_msgSend)([hostClass alloc], init, keyboard, _scene);
        else WDLog(@"THIẾU: _UIKeyboardLayerHostView");
    }
    WDLog(@"Bàn phím trong khung: %@", keyboard ? (_keyboardView ? @"có" : @"có lớp nhưng không dựng được") : @"không");
    return YES;
}

- (void)takeKeyboard:(BOOL)take {
    if (!_scene) return;
    id workspace = WDGet((id)NSClassFromString(@"SBMainWorkspace"), @"sharedInstance") ?: WDGet((id)NSClassFromString(@"SBWorkspace"), @"mainWorkspace");
    id controller = WDGet(workspace, @"keyboardFocusController");
    SEL request = NSSelectorFromString(@"userFocusRequestForScene:reason:completion:"), remove = NSSelectorFromString(@"removeKeyboardFocusFromScene:");
    @try {
        if (take && [controller respondsToSelector:request]) {
            void (^done)(void) = ^{ WDLog(@"iOS đã trả lời yêu cầu bàn phím"); };
            ((void (*)(id, SEL, id, id, id))objc_msgSend)(controller, request, _scene, @"ChatHTPN", done);
            WDLog(@"Xin bàn phím cho app trong khung");
        } else if (!take && [controller respondsToSelector:remove]) {
            ((void (*)(id, SEL, id))objc_msgSend)(controller, remove, _scene);
        } else {
            WDLog(@"THIẾU: bộ điều khiển bàn phím %@", [controller class]);
        }
    } @catch (NSException *exception) { WDLog(@"Xin bàn phím lỗi: %@", exception); }
}

#pragma mark Kết thúc

- (void)endWithReason:(NSString *)reason {
    if (!_running) return;
    WDLog(@"Kết thúc: %@", reason);
    [self stopKeepingApp:NO];
    if (self.onEnd) self.onEnd(reason);
}

- (void)stopKeepingApp:(BOOL)keep {
    if (!_running) return;
    _running = NO;
    WDLog(@"Đóng %@, giữ app chạy=%d", _bundleID, keep);
    if (_appView && !keep) [self takeKeyboard:NO];
    [_timer invalidate];
    _timer = nil;
    if (_watching) {
        @try { [_layers removeObserver:self forKeyPath:@"layers"]; } @catch (NSException *exception) {}
        _watching = NO;
    }
    WDKeep(nil);
    @try {
        [_keyboardView removeFromSuperview];
        [_appView removeFromSuperview];
        _keyboardView = nil;
        _appView = nil;
        WDCall(_presenter, @"deactivate");
        WDCall(_presenter, @"invalidate");
        _presenter = nil;
        // Luôn trả app về cỡ toàn màn hình.
        if (_scene && WDFlag(_scene, @"isValid", YES)) WDUpdateScene(_scene, keep, UIScreen.mainScreen.bounds.size);
    } @catch (NSException *exception) { WDLog(@"Đóng lỗi: %@", exception); }
    _scene = nil;
    _layers = nil;
}

@end
