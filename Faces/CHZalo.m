// Đọc tên và link ảnh của chat đang mở trong Zalo. Phần dò đối tượng lấy từ ZaloHTPN (HTThread.m).
#import "CHFaces.h"
#import <QuartzCore/QuartzCore.h>
#import <mach/mach.h>
#import <malloc/malloc.h>
#import <objc/runtime.h>

static BOOL HTMatch(NSString *s, NSString *pattern) {
    return [s rangeOfString:pattern options:NSRegularExpressionSearch | NSCaseInsensitiveSearch].location != NSNotFound;
}

#pragma mark - Đọc đối tượng

/// Con trỏ có đúng là đối tượng còn sống không. Trường kiểu assign có thể trỏ vào vùng đã giải phóng.
static BOOL HTAlive(const void *ptr) {
    if (!ptr) return NO;
    if ((uintptr_t)ptr >> 63) return YES; // tagged pointer
    if ((uintptr_t)ptr & 7) return NO;
    uintptr_t isa = 0;
    vm_size_t got = 0;
    if (vm_read_overwrite(mach_task_self(), (vm_address_t)ptr, sizeof isa, (vm_address_t)&isa, &got) != KERN_SUCCESS) return NO;
    static NSMutableSet<NSNumber *> *classes;
    static int known;
    static CFTimeInterval checked;
    CFTimeInterval now = CACurrentMediaTime();
    // Class mới có thể được nạp thêm khi app chạy; kiểm tra lại nhiều nhất 5 giây một lần.
    BOOL stale = !classes || (now - checked > 5 && objc_getClassList(NULL, 0) != known);
    if (!classes || now - checked > 5) checked = now;
    if (stale) {
        known = objc_getClassList(NULL, 0);
        classes = [NSMutableSet set];
        unsigned n = 0;
        Class *list = objc_copyClassList(&n);
        for (unsigned i = 0; i < n; i++) [classes addObject:@((uintptr_t)(__bridge void *)list[i])];
        free(list);
    }
    uintptr_t cls = isa & 0x0000000ffffffff8ULL;
    if (![classes containsObject:@(cls)]) return NO;
    size_t size = malloc_size(ptr);
    return size >= class_getInstanceSize((__bridge Class)(void *)cls) || (!size && (__bridge Class)(void *)cls == object_getClass(@"hằng"));
}

/// Giá trị một ivar kiểu đối tượng, nil nếu không có hoặc không an toàn.
static id HTField(id obj, NSString *name) {
    if (!obj) return nil;
    Ivar iv = class_getInstanceVariable(object_getClass(obj), name.UTF8String);
    const char *type = iv ? ivar_getTypeEncoding(iv) : NULL;
    if (!type || type[0] != '@' || type[1] == '?') return nil;
    const void *raw = *(const void **)((const char *)(__bridge const void *)obj + ivar_getOffset(iv));
    return HTAlive(raw) ? (__bridge id)raw : nil;
}

/// Gọi getter không tham số trả về đối tượng.
static id HTGet(id obj, NSString *name) {
    SEL sel = NSSelectorFromString(name);
    if (!obj || ![obj respondsToSelector:sel]) return nil;
    NSMethodSignature *sig = [obj methodSignatureForSelector:sel];
    if (sig.numberOfArguments != 2 || sig.methodReturnType[0] != '@') return nil;
    return ((id (*)(id, SEL))[obj methodForSelector:sel])(obj, sel);
}

static NSString *HTString(id obj, NSArray<NSString *> *fields) {
    for (NSString *f in fields) {
        id v = HTField(obj, f) ?: HTGet(obj, [f hasPrefix:@"_"] ? [f substringFromIndex:1] : f);
        if ([v isKindOfClass:NSString.class] && [v length]) return [v copy];
    }
    return nil;
}

#pragma mark - Tìm màn hình chat

static void HTCollectControllers(UIViewController *vc, NSMutableArray *out, int depth) {
    if (!vc || depth > 20) return;
    if (vc.viewIfLoaded.window && !vc.view.hidden) [out addObject:vc];
    for (UIViewController *child in vc.childViewControllers) HTCollectControllers(child, out, depth + 1);
    if (vc.presentedViewController.presentingViewController == vc) HTCollectControllers(vc.presentedViewController, out, depth + 1);
}

static NSArray<UIViewController *> *HTVisibleControllers(UIWindowScene *scene) {
    NSMutableArray *out = [NSMutableArray array];
    for (UIWindow *w in scene.windows)
        if (!w.hidden && ![NSStringFromClass(w.class) isEqualToString:@"HTOverlayWindow"]) HTCollectControllers(w.rootViewController, out, 0);
    return out;
}

static UIViewController *HTChatController(UIWindowScene *scene) {
    Class base = NSClassFromString(@"BaseChatTVC") ?: NSClassFromString(@"ChatTableViewController");
    if (!base) return nil;
    for (UIViewController *vc in HTVisibleControllers(scene).reverseObjectEnumerator)
        if ([vc isKindOfClass:base]) return vc;
    return nil;
}

#pragma mark -

BOOL CHZaloChat(UIWindowScene *scene, NSString **name, NSString **link) {
    UIViewController *vc = HTChatController(scene);
    if (!vc) return NO;
    id model = HTField(vc, @"_conversationModel");
    NSString *rowID = HTString(model, @[@"_threadId"]) ?: HTString(vc, @[@"_toUserID"]);
    BOOL group = HTMatch(NSStringFromClass(vc.class), @"group") || HTMatch(NSStringFromClass([model class]) ?: @"", @"group");
    id profile = HTField(vc, @"_profileEntity");
    *name = HTString(vc, @[@"_displayName", @"_titleString"]) ?: vc.title ?: vc.navigationItem.title ?: HTString(profile, @[@"displayname"]);
    id owner = nil;
    if (group) {
        for (NSString *f in @[@"_groupEntity", @"_groupInfo", @"_groupInfoEntity", @"_profileEntity"]) if ((owner = HTField(vc, f))) break;
    } else if (rowID && [HTString(profile, @[@"userid"]) isEqualToString:rowID]) {
        owner = profile;    // hồ sơ phải đúng là của người đang chat
    }
    NSString *found = HTString(owner, @[@"_avatarurlfull", @"avatarurl", @"_avatarurl", @"_avatar", @"avatar"]);
    *link = found && HTMatch(found, @"^https?://") ? found : nil;
    return YES;
}
