// Cử chỉ trên thanh trạng thái để ẩn/hiện bong bóng, bắt được cả khi đang ở trong app khác.
// Chỉ đứng nhìn, không chặn chạm của iOS hay của tweak khác.
#import <UIKit/UIKit.h>
#import <UIKit/UIGestureRecognizerSubclass.h>
#import <objc/message.h>
#import "WDUtil.h"
#import "WDWindow.h"

typedef NS_ENUM(NSInteger, WDGesture) { WDGestureOff, WDGestureDoubleTap, WDGestureHold, WDGestureSwipe };

@interface WDStatusGesture : UIGestureRecognizer <UIGestureRecognizerDelegate>
@end

@implementation WDStatusGesture {
    CGPoint _start;
    NSTimeInterval _began, _lastTap;
    BOOL _done;
    NSUInteger _turn;
}

- (BOOL)canPreventGestureRecognizer:(UIGestureRecognizer *)other { return NO; }
- (BOOL)canBePreventedByGestureRecognizer:(UIGestureRecognizer *)other { return NO; }
- (BOOL)shouldRequireFailureOfGestureRecognizer:(UIGestureRecognizer *)other { return NO; }
- (BOOL)shouldBeRequiredToFailByGestureRecognizer:(UIGestureRecognizer *)other { return NO; }

static WDGesture WDKind(void) { return (WDGesture)WDNumber(@"gesture", WDGestureDoubleTap); }

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gesture shouldReceiveTouch:(UITouch *)touch {
    if (WDKind() == WDGestureOff || !WDEnabledCached()) return NO;
    CGPoint point = [touch locationInView:nil];
    if (point.y > 54) return NO;
    int side = (int)WDNumber(@"side", 0);       // 0 trái, 1 phải, 2 cả hai
    BOOL right = point.x > UIScreen.mainScreen.bounds.size.width / 2;
    return side == 2 || right == (side == 1);
}

- (void)fire {
    _done = YES;
    _lastTap = 0;
    WDLog(@"Cử chỉ trên thanh trạng thái");
    dispatch_async(dispatch_get_main_queue(), ^{ [WDWindow.shared toggleHidden]; });
}

- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    UITouch *touch = touches.anyObject;
    if (touches.count > 1 || self.numberOfTouches > 1) {
        self.state = UIGestureRecognizerStateFailed;
        return;
    }
    _start = [touch locationInView:nil];
    _began = touch.timestamp;
    _done = NO;
    NSUInteger turn = ++_turn;
    if (WDKind() != WDGestureHold) return;
    __weak WDStatusGesture *weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        WDStatusGesture *gesture = weakSelf;
        if (gesture && gesture->_turn == turn && !gesture->_done) [gesture fire];
    });
}

- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    CGPoint point = [touches.anyObject locationInView:nil];
    CGFloat x = fabs(point.x - _start.x), y = fabs(point.y - _start.y);
    if (WDKind() == WDGestureHold && hypot(x, y) > 12) _done = YES;     // kéo rồi, không còn là nhấn giữ
    if (WDKind() == WDGestureSwipe && !_done) {
        if (y > 30) _done = YES;
        else if (x > 60) [self fire];
    }
}

- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    UITouch *touch = touches.anyObject;
    CGPoint point = [touch locationInView:nil];
    _turn++;
    if (WDKind() == WDGestureDoubleTap) {
        BOOL tap = hypot(point.x - _start.x, point.y - _start.y) < 14 && touch.timestamp - _began < 0.3;
        if (tap && _lastTap > 0 && touch.timestamp - _lastTap < 0.45) [self fire];
        else _lastTap = tap ? touch.timestamp : 0;
    }
    self.state = UIGestureRecognizerStateFailed;
}

- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    _turn++;
    self.state = UIGestureRecognizerStateFailed;
}

@end

void WDInstallStatusGesture(void) {
    static WDStatusGesture *gesture;
    if (gesture) return;
    id manager = WDGet((id)NSClassFromString(@"_UISystemGestureManager"), @"sharedInstance");
    id identity = WDGet(WDGet(UIScreen.mainScreen, @"displayConfiguration"), @"identity");
    SEL add = NSSelectorFromString(@"addGestureRecognizer:toDisplayWithIdentity:");
    if (!identity || ![manager respondsToSelector:add]) {
        WDLog(@"THIẾU: chỗ gắn cử chỉ thanh trạng thái (%@, %@)", [manager class], identity);
        return;
    }
    gesture = [WDStatusGesture new];
    gesture.delegate = gesture;
    gesture.cancelsTouchesInView = NO;
    gesture.delaysTouchesBegan = NO;
    gesture.delaysTouchesEnded = NO;
    ((void (*)(id, SEL, id, id))objc_msgSend)(manager, add, gesture, identity);
    WDLog(@"Đã gắn cử chỉ thanh trạng thái");
}
