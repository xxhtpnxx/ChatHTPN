#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <notify.h>
#import <substrate.h>
#import "CHUtil.h"
#import "CHStore.h"
#import "CHBubbles.h"
#import "CHFaceFile.h"

// Lỗi ở phần bong bóng không được phép làm hỏng thông báo của iOS.
static void CHSafely(dispatch_block_t block) {
    dispatch_async(dispatch_get_main_queue(), ^{
        @try { block(); } @catch (NSException *exception) { CHLog(@"Lỗi: %@", exception); }
    });
}

// Dọn thư mục chung và đặt các file đánh dấu cho phần chạy trong Zalo/Messenger.
static void CHPrepareFolder(void) {
    BOOL enabled = CHPrefs.enabled, history = CHPrefs.savesHistory;
    NSMutableSet<NSString *> *blocked = [NSMutableSet set];
    for (NSString *key in CHPrefs.blockedChats) {
        NSRange bar = [key rangeOfString:@"|"];
        if (bar.location != NSNotFound) [blocked addObject:CHChatFile([key substringToIndex:bar.location], [key substringFromIndex:bar.location + 1], @".x").lastPathComponent];
    }
    static dispatch_queue_t queue;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ queue = dispatch_queue_create("com.htpn.chathtpn.folder", DISPATCH_QUEUE_SERIAL); });
    dispatch_async(queue, ^{
        NSFileManager *files = NSFileManager.defaultManager;
        if (!enabled) {
            // Tắt tweak: ngừng lưu nhưng không tự ý xoá tin đã lưu.
            [files removeItemAtPath:CHHistoryMarker() error:nil];
            return;
        }
        NSError *error = nil;
        if (![files createDirectoryAtPath:kCHFolder withIntermediateDirectories:YES attributes:nil error:&error]) CHLog(@"Không tạo được thư mục: %@", error);
        if (history) [files createFileAtPath:CHHistoryMarker() contents:NSData.data attributes:nil];
        else [files removeItemAtPath:CHHistoryMarker() error:nil];

        NSMutableArray<NSString *> *faces = [NSMutableArray array], *pictures = [NSMutableArray array];
        NSMutableDictionary<NSString *, NSDate *> *dates = [NSMutableDictionary dictionary];
        NSInteger saved = 0;
        for (NSString *name in [files contentsOfDirectoryAtPath:kCHFolder error:nil]) {
            NSString *path = [kCHFolder stringByAppendingPathComponent:name];
            NSDate *date = [files attributesOfItemAtPath:path error:nil].fileModificationDate ?: NSDate.distantPast;
            if ([name hasSuffix:@"-2.jpg"]) {
                [faces addObject:path];
                dates[path] = date;
            } else if ([name hasSuffix:@".m.jpg"]) {
                if (-date.timeIntervalSinceNow > CH_MAX_AGE) {
                    [files removeItemAtPath:path error:nil];
                } else {
                    [pictures addObject:path];
                    dates[path] = date;
                }
            } else if ([name hasSuffix:@".jpg"]) {
                [files removeItemAtPath:path error:nil];        // ảnh của bản cũ, có thể dính số phút ở góc
            } else if ([name hasSuffix:@".json"]) {
                if (-date.timeIntervalSinceNow > CH_MAX_AGE) [files removeItemAtPath:path error:nil];
                else saved++;
            } else if ([name hasSuffix:@".x"] && ![blocked containsObject:name]) {
                [files removeItemAtPath:path error:nil];
            }
        }
        for (NSString *name in blocked) [files createFileAtPath:[kCHFolder stringByAppendingPathComponent:name] contents:NSData.data attributes:nil];
        [faces sortUsingComparator:^NSComparisonResult(NSString *a, NSString *b) { return [dates[b] compare:dates[a]]; }];
        for (NSUInteger i = 600; i < faces.count; i++) [files removeItemAtPath:faces[i] error:nil];
        [pictures sortUsingComparator:^NSComparisonResult(NSString *a, NSString *b) { return [dates[b] compare:dates[a]]; }];
        for (NSUInteger i = 800; i < pictures.count; i++) [files removeItemAtPath:pictures[i] error:nil];
        CHLog(@"Đang có %lu ảnh đại diện, %ld file tin nhắn", (unsigned long)faces.count, (long)saved);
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
        CHPrepareFolder();
        CHLog(@"ChatHTPN %@ khởi động trên iOS %@", CH_VERSION, NSProcessInfo.processInfo.operatingSystemVersionString);
        const char *dispatcher = "NCNotificationDispatcher";
        CHHook(dispatcher, @"postNotificationWithRequest:", 1, (IMP)hook_post, &orig_post);
        CHHook(dispatcher, @"modifyNotificationWithRequest:", 1, (IMP)hook_modify, &orig_modify);
        CHHook(dispatcher, @"withdrawNotificationWithRequest:", 1, (IMP)hook_withdraw, &orig_withdraw);

        CHStore.shared.onChange = ^(CHChat *incoming) {
            if (incoming) [CHBubbles.shared reveal];    // có tin mới thì hiện lại dù đang ẩn
            else [CHBubbles.shared refresh];
        };

        int token;
        dispatch_queue_t main = dispatch_get_main_queue();
        notify_register_dispatch("com.htpn.chathtpn/reload", &token, main, ^(int t) {
            CHSafely(^{
                [CHPrefs reload];
                [CHStore.shared dropDisallowed];
                CHPrepareFolder();
            });
        });
        notify_register_dispatch(CH_INPUT_HEIGHT, &token, main, ^(int t) {
            uint64_t height = 0;
            notify_get_state(t, &height);
            CHSafely(^{ [CHBubbles.shared inputHeightChanged:height]; });
        });
        notify_register_dispatch(CH_INPUT_SEND, &token, main, ^(int t) {
            CHSafely(^{ [CHBubbles.shared inputSent]; });
        });
        notify_register_dispatch(CH_REPLY_DONE, &token, main, ^(int t) {
            CHSafely(^{ [CHStore.shared replyAnswered]; });
        });
        notify_register_dispatch(CH_META_NOTE, &token, main, ^(int t) {
            CHSafely(^{ [CHStore.shared readMeta]; });
        });
        notify_register_dispatch("com.htpn.chathtpn/clear", &token, main, ^(int t) {
            CHSafely(^{ [CHStore.shared clearHistory]; });
        });
        notify_register_dispatch("com.htpn.chathtpn/rules", &token, main, ^(int t) {
            CHSafely(^{ CHPrepareFolder(); });
        });
        notify_register_dispatch(CH_FACE_NOTE, &token, main, ^(int t) {
            CHSafely(^{ [CHStore.shared reloadFaces]; });
        });
        notify_register_dispatch("com.htpn.chathtpn/show", &token, main, ^(int t) {
            CHSafely(^{ [CHBubbles.shared reveal]; });
        });
        notify_register_dispatch("com.htpn.chathtpn/test", &token, main, ^(int t) {
            CHSafely(^{ [CHStore.shared addTestChat]; });
        });
        notify_register_dispatch("com.apple.springboard.lockstate", &token, main, ^(int t) {
            CHSafely(^{ [CHBubbles.shared refresh]; });
        });
    }
}
