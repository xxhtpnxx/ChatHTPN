// Đọc tên và link ảnh của chat đang mở trong Zalo. Phần dò đối tượng lấy từ ZaloHTPN (HTThread.m).
#import "CHFaces.h"
#import "CHHistory.h"
#import "../CHFaceFile.h"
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

UIViewController *CHZaloController(UIWindowScene *scene) { return HTChatController(scene); }

BOOL CHZaloIsGroup(UIViewController *vc) {
    id model = HTField(vc, @"_conversationModel");
    return HTMatch(NSStringFromClass(vc.class), @"group") || HTMatch(NSStringFromClass([model class]) ?: @"", @"group");
}

static NSString *CHImageLink(id owner) {
    NSString *link = HTString(owner, @[@"_avatarurlfull", @"avatarurl", @"_avatarurl", @"_avatarUrl", @"_avatarURL", @"_fullAvatar", @"_fullAvt", @"_avatar", @"_avt", @"avatar"]);
    return link && HTMatch(link, @"^https?://") ? link : nil;
}

BOOL CHZaloChat(UIWindowScene *scene, NSString **name, NSString **link) {
    UIViewController *vc = HTChatController(scene);
    if (!vc) return NO;
    id model = HTField(vc, @"_conversationModel");
    NSString *rowID = HTString(model, @[@"_threadId"]) ?: HTString(vc, @[@"_toUserID"]);
    id profile = HTField(vc, @"_profileEntity");
    *name = HTString(vc, @[@"_displayName", @"_titleString"]) ?: vc.title ?: vc.navigationItem.title ?: HTString(profile, @[@"displayname"]);
    *link = nil;
    if (!CHZaloIsGroup(vc)) {
        // Hồ sơ phải đúng là của người đang chat, vì Zalo có thể nạp hồ sơ chậm hơn màn hình.
        if (rowID && [HTString(profile, @[@"userid"]) isEqualToString:rowID]) *link = CHImageLink(profile);
        return YES;
    }
    // Nhóm: tìm trong mọi trường có tên "group" của màn hình chat và của model.
    for (id owner in @[vc, model ?: NSNull.null]) {
        for (Class c = object_getClass(owner); c && !*link && c != UIViewController.class && c != NSObject.class; c = class_getSuperclass(c)) {
            unsigned count = 0;
            Ivar *list = class_copyIvarList(c, &count);
            for (unsigned i = 0; i < count && !*link; i++) {
                NSString *field = @(ivar_getName(list[i]) ?: "");
                if (HTMatch(field, @"group|conversation")) *link = CHImageLink(HTField(owner, field));
            }
            free(list);
        }
    }
    return YES;
}

/// Trường đầu tiên khớp tên, trả về số hoặc đối tượng.
static id CHValue(id obj, NSString *pattern, BOOL (^good)(id value)) {
    for (Class c = object_getClass(obj); c && c != NSObject.class; c = class_getSuperclass(c)) {
        unsigned count = 0;
        Ivar *list = class_copyIvarList(c, &count);
        id found = nil;
        for (unsigned i = 0; i < count && !found; i++) {
            NSString *name = @(ivar_getName(list[i]) ?: "");
            const char *type = ivar_getTypeEncoding(list[i]);
            if (!type || !HTMatch(name, pattern)) continue;
            const char *at = (const char *)(__bridge const void *)obj + ivar_getOffset(list[i]);
            id value = nil;
            if (type[0] == 'q' || type[0] == 'Q') value = @(*(const long long *)at);
            else if (type[0] == 'd') value = @(*(const double *)at);
            else if (type[0] == 'i' || type[0] == 'I') value = @(*(const int *)at);
            else if (type[0] == '@') value = HTField(obj, name);
            if (value && good(value)) found = value;
        }
        free(list);
        if (found) return found;
    }
    return nil;
}

static double CHSeconds(id value) {
    double number = [value isKindOfClass:NSDate.class] ? [value timeIntervalSince1970] :
        [value isKindOfClass:NSNumber.class] || [value isKindOfClass:NSString.class] ? [value doubleValue] : 0;
    if (number > 1e12) number /= 1000;
    return number > 1.4e9 && number < NSDate.date.timeIntervalSince1970 + 86400 ? number : 0;
}

static id CHEntity(UIView *cell) {
    Class chat = NSClassFromString(@"ChatEntity");
    if (!chat) return nil;
    for (NSString *a in @[@"object", @"item", @"tableItem", @"talkItem"]) {
        id item = HTGet(cell, a) ?: HTField(cell, [@"_" stringByAppendingString:a]);
        if (!item) continue;
        if ([item isKindOfClass:chat]) return item;
        for (NSString *b in @[@"chatEntity", @"chat", @"entity", @"message", @"talk"]) {
            id v = HTField(item, [@"_" stringByAppendingString:b]) ?: HTField(item, b) ?: HTGet(item, b);
            if ([v isKindOfClass:chat]) return v;
        }
    }
    return nil;
}

#pragma mark Ảnh và tệp

static BOOL CHIsPicture(NSString *link) {
    NSString *host = [NSURL URLWithString:link].host.lowercaseString;
    if (!host) return NO;
    BOOL zalo = NO;
    for (NSString *domain in @[@"zdn.vn", @"zadn.vn", @"zalo.me", @"zaloapp.com", @"zmdcdn.me", @"dlfl.vn", @"dlmd.me"]) {
        if ([host isEqualToString:domain] || [host hasSuffix:[@"." stringByAppendingString:domain]]) zalo = YES;
    }
    return zalo && !HTMatch(link, @"\\.(m4a|aac|amr|mp3|mp4|mov|m3u8|deb|zip|rar|pdf|docx?|xlsx?|pptx?|apk|ipa)(\\?|$)") && !HTMatch(host, @"ava");
}

static NSString *CHFileName(NSString *text) {
    return text.length < 200 && HTMatch(text, @"^[^/\\n]+\\.[A-Za-z0-9]{2,5}$") ? text : nil;
}

/// Tìm link ảnh (ưu tiên bản nhỏ) và tên tệp trong dữ liệu dạng JSON.
static void CHReadParts(id value, NSString *key, NSString **link, NSString **title, int depth) {
    if (depth > 5) return;
    if ([value isKindOfClass:NSDictionary.class]) {
        NSArray *keys = [[value allKeys] sortedArrayUsingComparator:^NSComparisonResult(id a, id b) {
            BOOL small = HTMatch([a description], @"thumb"), other = HTMatch([b description], @"thumb");
            return small == other ? NSOrderedSame : small ? NSOrderedAscending : NSOrderedDescending;
        }];
        for (id name in keys) CHReadParts([value objectForKey:name], [name description], link, title, depth + 1);
    } else if ([value isKindOfClass:NSArray.class]) {
        for (id item in value) CHReadParts(item, key, link, title, depth + 1);
    } else if ([value isKindOfClass:NSString.class]) {
        if ([value hasPrefix:@"{"]) {
            id inner = [NSJSONSerialization JSONObjectWithData:[value dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
            if (inner) CHReadParts(inner, key, link, title, depth + 1);
        } else if (!*link && CHIsPicture(value)) {
            *link = [value copy];
        } else if (!*title && HTMatch(key, @"title|name")) {
            *title = [CHFileName(value) copy];
        }
    }
}

static void CHReadIvars(id entity, NSString **link, NSString **title) {
    for (Class c = object_getClass(entity); c && c != NSObject.class; c = class_getSuperclass(c)) {
        unsigned count = 0;
        Ivar *list = class_copyIvarList(c, &count);
        for (unsigned i = 0; i < count; i++) {
            const char *type = ivar_getTypeEncoding(list[i]);
            NSString *name = @(ivar_getName(list[i]) ?: "");
            if (!type || type[0] != '@') continue;
            id value = HTField(entity, name);
            if ([value isKindOfClass:NSString.class] || [value isKindOfClass:NSDictionary.class] || [value isKindOfClass:NSArray.class]) CHReadParts(value, name, link, title, 0);
        }
        free(list);
    }
}

/// Ghi tên và kiểu các trường của tin nhắn (không ghi giá trị), một lần mỗi lần mở app.
static void CHDescribeEntity(id entity) {
    static BOOL done;
    if (done) return;
    done = YES;
    NSMutableArray *names = [NSMutableArray array];
    for (Class c = object_getClass(entity); c && c != NSObject.class; c = class_getSuperclass(c)) {
        unsigned count = 0;
        Ivar *list = class_copyIvarList(c, &count);
        for (unsigned i = 0; i < count; i++) [names addObject:[NSString stringWithFormat:@"%s %s", ivar_getName(list[i]) ?: "?", ivar_getTypeEncoding(list[i]) ?: "?"]];
        free(list);
    }
    CHNote([NSString stringWithFormat:@"%@: %@", [entity class], [names componentsJoinedByString:@"; "]]);
}

NSDictionary *CHZaloRow(UIView *cell, UIViewController *vc, BOOL group) {
    id entity = CHEntity(cell);
    if (!entity) return nil;
    NSString *text = HTString(entity, @[@"message"]);
    // Ảnh, sticker, ghi âm, tệp: Zalo để trống, để JSON hoặc để link.
    NSString *link = nil;
    BOOL json = [text hasPrefix:@"{"] || [text hasPrefix:@"[{"], url = HTMatch(text ?: @"", @"^https?://\\S*(zdn\\.vn|zadn\\.vn|zalo\\S*)/\\S*$");
    if (!text.length || json || url) {
        CHDescribeEntity(entity);
        id root = json ? [NSJSONSerialization JSONObjectWithData:[text dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil] : nil;
        NSString *title = nil;
        if (url && CHIsPicture(text)) link = text;
        if (root) CHReadParts(root, @"", &link, &title, 0);
        if (!link || !title) CHReadIvars(entity, &link, &title);
        text = title.length ? [CH_FILE_MARK stringByAppendingString:title] : CH_MEDIA_TEXT;
    }
    if (text.length > 4000) text = [text substringToIndex:4000];

    id model = HTField(vc, @"_conversationModel");
    NSString *sender = HTString(entity, @[@"fuid"]), *me = HTString(model, @[@"_ownerId"]);
    NSString *other = HTString(model, @[@"_threadId"]) ?: HTString(vc, @[@"_toUserID"]);
    BOOL mine = sender.length && ([sender isEqualToString:me] || [sender isEqualToString:@"0"] || (!group && other.length && ![sender isEqualToString:other]));
    NSMutableDictionary *row = [@{@"x": text, @"m": @(mine)} mutableCopy];
    if (group && !mine) {
        NSString *who = HTString(entity, @[@"_dName", @"dName", @"_displayName", @"_senderName", @"_fromName", @"_fname", @"_name"]);
        if (who.length && who.length < 80) row[@"s"] = who;
    }
    double time = CHSeconds(CHValue(entity, @"time|^_?ts$|date", ^BOOL(id value) { return CHSeconds(value) > 0; }));
    if (time > 0) row[@"t"] = @(time);
    id code = CHValue(entity, @"(msg|message)_?id$", ^BOOL(id value) {
        return [value isKindOfClass:NSNumber.class] ? [value longLongValue] > 0 : [value isKindOfClass:NSString.class] && [value longLongValue] > 0;
    });
    if (code) row[@"i"] = [code description];
    if (link) row[@"u"] = link;
    return row;
}
