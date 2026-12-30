#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <notify.h>
#import <substrate.h>
#import "CHUtil.h"
#import "CHStore.h"
#import "CHBubbles.h"

// Lỗi ở phần bong bóng không được phép làm hỏng thông báo của iOS.
static void CHSafely(dispatch_block_t block) {
    dispatch_async(dispatch_get_main_queue(), ^{
        @try { block(); } @catch (NSException *exception) { CHLog(@"Lỗi: %@", exception); }
    });
}

static void *(*orig_post)(id, SEL, id);
static void *hook_post(id self, SEL _cmd, id request) {
    void *result = orig_post(self, _cmd, request);
    CHSafely(^{ [CHStore.shared receive:request]; });
    return result;
}

static void *(*orig_modify)(id, SEL, id);
static void *hook_modify(id self, SEL _cmd, id request) {
    void *result = orig_modify(self, _cmd, request);
    CHSafely(^{ [CHStore.shared modify:request]; });
    return result;
}

static void *(*orig_withdraw)(id, SEL, id);
static void *hook_withdraw(id self, SEL _cmd, id request) {
    void *result = orig_withdraw(self, _cmd, request);
    CHSafely(^{ [CHStore.shared withdraw:request]; });
    return result;
}

// Chỉ hook khi class và hàm có thật với đúng số tham số; thiếu thì ghi log.
static void CHHook(const char *className, NSString *name, unsigned int arguments, IMP hook, void *original) {
    Class cls = objc_getClass(className);
    SEL selector = NSSelectorFromString(name);
    Method method = cls ? class_getInstanceMethod(cls, selector) : NULL;
    if (!method || method_getNumberOfArguments(method) != arguments + 2) {
        CHLog(@"THIẾU: -[%s %@]", className, name);
        return;
    }
    MSHookMessageEx(cls, selector, hook, (IMP *)original);
}

__attribute__((constructor)) static void CHInit(void) {
    @autoreleasepool {
        [CHPrefs reload];
        CHLog(@"Khởi động trên iOS %@", NSProcessInfo.processInfo.operatingSystemVersionString);
        const char *dispatcher = "NCNotificationDispatcher";
        CHHook(dispatcher, @"postNotificationWithRequest:", 1, (IMP)hook_post, &orig_post);
        CHHook(dispatcher, @"modifyNotificationWithRequest:", 1, (IMP)hook_modify, &orig_modify);
        CHHook(dispatcher, @"withdrawNotificationWithRequest:", 1, (IMP)hook_withdraw, &orig_withdraw);

        CHStore.shared.onChange = ^(CHChat *incoming) { [CHBubbles.shared refresh]; };

        int token;
        dispatch_queue_t main = dispatch_get_main_queue();
        notify_register_dispatch("com.htpn.chathtpn/reload", &token, main, ^(int t) {
            CHSafely(^{
                [CHPrefs reload];
                [CHStore.shared dropDisallowed];
            });
        });
        notify_register_dispatch("com.htpn.chathtpn/test", &token, main, ^(int t) {
            CHSafely(^{ [CHStore.shared addTestChat]; });
        });
        notify_register_dispatch("com.apple.springboard.lockstate", &token, main, ^(int t) {
            CHSafely(^{ [CHBubbles.shared refresh]; });
        });
    }
}
