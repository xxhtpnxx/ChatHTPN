// Nhận câu trả lời từ bong bóng và đưa cho app như khi người dùng trả lời từ thông báo.
// Dùng khi iOS không chịu chuyển, thường vì app đã rút thông báo đó đi.
#import <UIKit/UIKit.h>
#import <UserNotifications/UserNotifications.h>
#import <notify.h>
#import <objc/message.h>
#import "../CHFaceFile.h"

@interface CHTextResponse : UNTextInputNotificationResponse
@property (nonatomic, strong) UNNotification *chNotification;
@property (nonatomic, copy) NSString *chAction;
@property (nonatomic, copy) NSString *chText;
@end

@implementation CHTextResponse
- (UNNotification *)notification { return self.chNotification; }
- (NSString *)actionIdentifier { return self.chAction; }
- (NSString *)userText { return self.chText; }
- (UIScene *)targetScene { return nil; }
@end

static void CHAnswer(NSString *identifier, NSString *problem) {
    CHWriteJSON(@{@"id": identifier, @"ok": @(problem == nil), @"why": problem ?: @""}, [kCHFolder stringByAppendingPathComponent:@"tra-loi-xong.json"]);
    notify_post(CH_REPLY_DONE);
}

static void CHHandleReply(void) {
    NSDictionary *request = CHReadJSON([kCHFolder stringByAppendingPathComponent:@"tra-loi.json"]);
    NSString *identifier = request[@"id"], *action = request[@"action"], *text = request[@"text"], *archive = request[@"note"];
    for (id value in @[identifier ?: NSNull.null, action ?: NSNull.null, text ?: NSNull.null, archive ?: NSNull.null]) if (![value isKindOfClass:NSString.class]) return;
    if (![request[@"app"] isEqual:NSBundle.mainBundle.bundleIdentifier]) return;
    if (![request[@"t"] isKindOfClass:NSNumber.class] || fabs(NSDate.date.timeIntervalSince1970 - [request[@"t"] doubleValue]) > 12) return;
    // Mỗi câu chỉ xử lý một lần, dù bong bóng có gọi lại.
    static NSMutableSet *handled;
    if (!handled) handled = [NSMutableSet set];
    if ([handled containsObject:identifier]) return;
    [handled addObject:identifier];

    id<UNUserNotificationCenterDelegate> delegate = UNUserNotificationCenter.currentNotificationCenter.delegate;
    if (![delegate respondsToSelector:@selector(userNotificationCenter:didReceiveNotificationResponse:withCompletionHandler:)]) {
        CHAnswer(identifier, @"app không có hàm nhận trả lời");
        return;
    }
    NSData *data = [[NSData alloc] initWithBase64EncodedString:archive options:0];
    NSError *error = nil;
    UNNotification *notification = data ? [NSKeyedUnarchiver unarchivedObjectOfClass:UNNotification.class fromData:data error:&error] : nil;
    if (!notification) {
        CHAnswer(identifier, [NSString stringWithFormat:@"không đọc được thông báo: %@", error.localizedDescription ?: @"?"]);
        return;
    }
    CHTextResponse *response = ((id (*)(id, SEL))objc_msgSend)(CHTextResponse.class, NSSelectorFromString(@"alloc"));
    response.chNotification = notification;
    response.chAction = action;
    response.chText = text;

    UIApplication *app = UIApplication.sharedApplication;
    __block UIBackgroundTaskIdentifier task = UIBackgroundTaskInvalid;
    void (^end)(void) = ^{
        if (task == UIBackgroundTaskInvalid) return;
        [app endBackgroundTask:task];
        task = UIBackgroundTaskInvalid;
    };
    task = [app beginBackgroundTaskWithName:@"chathtpn.reply" expirationHandler:end];
    @try {
        [delegate userNotificationCenter:UNUserNotificationCenter.currentNotificationCenter didReceiveNotificationResponse:response withCompletionHandler:^{}];
        CHAnswer(identifier, nil);
    } @catch (NSException *exception) {
        CHAnswer(identifier, exception.reason ?: exception.name);
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 15 * NSEC_PER_SEC), dispatch_get_main_queue(), end);
}

__attribute__((constructor)) static void CHReplyInit(void) {
    if ([NSBundle.mainBundle.bundlePath hasSuffix:@".appex"]) return;
    int token;
    notify_register_dispatch(CH_REPLY_ASK, &token, dispatch_get_main_queue(), ^(int t) {
        @try { CHHandleReply(); } @catch (NSException *exception) { NSLog(@"[ChatHTPN] %@", exception); }
    });
}
