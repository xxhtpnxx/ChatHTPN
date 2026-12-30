// Chạy trong các app chat. Khi khung nổi nở ra lúc bàn phím đang lên, app (như Zalo) không tự tính lại chỗ của ô nhập
// (nó đã tính theo màn hình nửa chiều cao), nên ô nhập bị bàn phím che. Ở đây báo lại cho nó.
// Mở app bình thường thì chiều cao không đổi, phần này không làm gì.
#import <UIKit/UIKit.h>
#import <notify.h>

static __weak UIResponder *sResponder;

@interface UIResponder (WDFix)
- (void)wd_iAmFirst:(id)sender;
@end
@implementation UIResponder (WDFix)
- (void)wd_iAmFirst:(id)sender { sResponder = self; }
@end

@interface WDAppFix : NSObject
@end

@implementation WDAppFix {
    NSDictionary *_info;
    id _object;
    CGFloat _height;            // chiều cao cửa sổ lúc bàn phím bắt đầu lên
    NSTimer *_timer;
    int _ticks;
    BOOL _mine;                 // đang phát lại thông báo của chính mình
}

- (instancetype)init {
    if ((self = [super init])) {
        NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
        [center addObserver:self selector:@selector(willShow:) name:UIKeyboardWillShowNotification object:nil];
        [center addObserver:self selector:@selector(willHide:) name:UIKeyboardWillHideNotification object:nil];
    }
    return self;
}

- (UIView *)input {
    sResponder = nil;
    [UIApplication.sharedApplication sendAction:@selector(wd_iAmFirst:) to:nil from:nil forEvent:nil];
    UIResponder *responder = sResponder;
    return [responder isKindOfClass:UIView.class] && ((UIView *)responder).window ? (UIView *)responder : nil;
}

- (void)willShow:(NSNotification *)note {
    if (_mine || !note.userInfo) return;
    _info = note.userInfo;
    _object = note.object;
    CGFloat height = self.input.window.bounds.size.height;
    if (height < 1) return;
    _height = height;
    _ticks = 0;
    [_timer invalidate];
    _timer = [NSTimer scheduledTimerWithTimeInterval:0.05 target:self selector:@selector(tick) userInfo:nil repeats:YES];
}

- (void)willHide:(NSNotification *)note {
    if (_mine) return;
    _info = nil;
    [_timer invalidate];
    _timer = nil;
}

- (void)tick {
    CGFloat height = self.input.window.bounds.size.height;
    if (height > _height + 20) {
        [_timer invalidate];
        _timer = nil;
        [self fix:0];
    } else if (++_ticks > 40) {
        [_timer invalidate];
        _timer = nil;
    }
}

- (BOOL)covered {
    UIView *input = self.input;
    if (!input || !_info) return NO;
    CGFloat keyboard = [_info[UIKeyboardFrameEndUserInfoKey] CGRectValue].size.height;
    return CGRectGetMaxY([input convertRect:input.bounds toView:nil]) > input.window.bounds.size.height - keyboard + 2;
}

- (void)post:(NSArray *)names shown:(BOOL)shown {
    UIWindow *window = self.input.window;
    if (!window || !_info) return;
    CGSize size = window.bounds.size;
    CGFloat keyboard = [_info[UIKeyboardFrameEndUserInfoKey] CGRectValue].size.height;
    NSValue *up = [NSValue valueWithCGRect:CGRectMake(0, size.height - keyboard, size.width, keyboard)];
    NSValue *down = [NSValue valueWithCGRect:CGRectMake(0, size.height, size.width, keyboard)];
    NSMutableDictionary *info = [_info mutableCopy];
    info[UIKeyboardFrameBeginUserInfoKey] = shown ? down : up;
    info[UIKeyboardFrameEndUserInfoKey] = shown ? up : down;
    info[UIKeyboardAnimationDurationUserInfoKey] = @0.15;
    _mine = YES;
    @try {
        for (NSNotificationName name in names) [NSNotificationCenter.defaultCenter postNotificationName:name object:_object userInfo:info];
    } @catch (NSException *exception) { NSLog(@"[ChatHTPNCuaSo] %@", exception); }
    _mine = NO;
}

// Thử từ nhẹ tới mạnh, mỗi bước chỉ làm khi ô nhập vẫn còn bị che.
- (void)fix:(int)step {
    if (!_info) return;
    BOOL covered = self.covered;
    if (!covered || step > 3) {
        // Báo cho SpringBoard ghi nhật ký: sửa được ở bước mấy, 100 là không được.
        static int token = NOTIFY_TOKEN_INVALID;
        if (token == NOTIFY_TOKEN_INVALID) notify_register_check("com.htpn.chathtpncuaso/input", &token);
        notify_set_state(token, covered ? 100 : step);
        notify_post("com.htpn.chathtpncuaso/input");
        return;
    }
    NSArray *show = @[UIKeyboardWillChangeFrameNotification, UIKeyboardWillShowNotification, UIKeyboardDidChangeFrameNotification, UIKeyboardDidShowNotification];
    UIView *input = self.input;
    if (step == 0) {
        [self post:show shown:YES];
    } else if (step == 1) {
        [self post:@[UIKeyboardWillChangeFrameNotification, UIKeyboardWillHideNotification] shown:NO];
        [self post:show shown:YES];
    } else if (step == 2 && [input isKindOfClass:UITextView.class]) {
        UITextView *text = (UITextView *)input;
        if ([text.delegate respondsToSelector:@selector(textViewDidChange:)]) [text.delegate textViewDidChange:text];
        [NSNotificationCenter.defaultCenter postNotificationName:UITextViewTextDidChangeNotification object:text];
    } else if (step == 3 && [input conformsToProtocol:@protocol(UITextInput)] && !((id<UITextInput>)input).markedTextRange) {
        // Giống hệt việc tự tay gõ một phím rồi xóa đi.
        [(id<UIKeyInput>)input insertText:@" "];
        [(id<UIKeyInput>)input deleteBackward];
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.22 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [self fix:step + 1]; });
}

@end

__attribute__((constructor)) static void WDAppInit(void) {
    static __attribute__((unused)) WDAppFix *fix;
    dispatch_async(dispatch_get_main_queue(), ^{ fix = [WDAppFix new]; });
}
