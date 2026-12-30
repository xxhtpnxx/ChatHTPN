#import "CHUtil.h"
#import <objc/runtime.h>
#import <objc/message.h>
#import <dlfcn.h>
#import <notify.h>

static NSString *const kDomain = @"com.htpn.chathtpn";
static NSString *const kLogPath = @"/var/mobile/Library/Preferences/ChatHTPN.log";

id CHGet(id object, NSString *selectorName) {
    SEL selector = NSSelectorFromString(selectorName);
    if (!object || ![object respondsToSelector:selector]) return nil;
    NSMethodSignature *signature = [object methodSignatureForSelector:selector];
    if (signature.numberOfArguments != 2 || signature.methodReturnType[0] != '@') return nil;
    return ((id (*)(id, SEL))objc_msgSend)(object, selector);
}

NSInteger CHGetInteger(id object, NSString *selectorName, NSInteger fallback) {
    SEL selector = NSSelectorFromString(selectorName);
    if (!object || ![object respondsToSelector:selector]) return fallback;
    NSMethodSignature *signature = [object methodSignatureForSelector:selector];
    char type = signature.methodReturnType[0];
    if (signature.numberOfArguments != 2 || (type != 'q' && type != 'Q')) return fallback;
    return ((NSInteger (*)(id, SEL))objc_msgSend)(object, selector);
}

NSString *CHString(id value) {
    if ([value isKindOfClass:NSAttributedString.class]) value = [value string];
    return ([value isKindOfClass:NSString.class] && [value length]) ? value : nil;
}

void CHLog(NSString *format, ...) {
    va_list args;
    va_start(args, format);
    NSString *text = [[NSString alloc] initWithFormat:format arguments:args];
    va_end(args);
    NSLog(@"[ChatHTPN] %@", text);

    static dispatch_queue_t queue;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ queue = dispatch_queue_create("com.htpn.chathtpn.log", DISPATCH_QUEUE_SERIAL); });
    NSDate *now = [NSDate date];
    dispatch_async(queue, ^{
        static NSDateFormatter *formatter;
        if (!formatter) {
            formatter = [NSDateFormatter new];
            formatter.dateFormat = @"dd/MM HH:mm:ss";
        }
        NSFileManager *files = NSFileManager.defaultManager;
        if ([[files attributesOfItemAtPath:kLogPath error:nil] fileSize] > 200 * 1024) [files removeItemAtPath:kLogPath error:nil];
        if (![files fileExistsAtPath:kLogPath]) [files createFileAtPath:kLogPath contents:nil attributes:nil];
        NSFileHandle *handle = [NSFileHandle fileHandleForWritingAtPath:kLogPath];
        [handle seekToEndReturningOffset:nil error:nil];
        NSString *line = [NSString stringWithFormat:@"%@  %@\n", [formatter stringFromDate:now], text];
        [handle writeData:[line dataUsingEncoding:NSUTF8StringEncoding] error:nil];
        [handle closeAndReturnError:nil];
    });
}

BOOL CHDeviceLocked(void) {
    static int token = NOTIFY_TOKEN_INVALID;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ notify_register_check("com.apple.springboard.lockstate", &token); });
    uint64_t state = 0;
    notify_get_state(token, &state);
    return state != 0;
}

static BOOL CHGetFlag(id object, NSString *selectorName) {
    SEL selector = NSSelectorFromString(selectorName);
    if (![object respondsToSelector:selector]) return NO;
    NSMethodSignature *signature = [object methodSignatureForSelector:selector];
    char type = signature.methodReturnType[0];
    if (signature.numberOfArguments != 2 || (type != 'B' && type != 'c')) return NO;
    return ((BOOL (*)(id, SEL))objc_msgSend)(object, selector);
}

NSString *CHFrontmostApp(void) {
    UIApplication *springboard = UIApplication.sharedApplication;
    if (CHGetFlag(springboard, @"isShowingHomescreen")) return nil;
    return CHString(CHGet(CHGet(springboard, @"_accessibilityFrontMostApplication"), @"bundleIdentifier"));
}

void CHLogMethods(id object, NSString *pattern) {
    NSMutableArray *names = [NSMutableArray array];
    for (Class c = object_getClass(object); c && c != NSObject.class; c = class_getSuperclass(c)) {
        unsigned int count = 0;
        Method *methods = class_copyMethodList(c, &count);
        for (unsigned int i = 0; i < count; i++) {
            NSString *name = NSStringFromSelector(method_getName(methods[i]));
            if ([name rangeOfString:pattern options:NSRegularExpressionSearch | NSCaseInsensitiveSearch].location != NSNotFound) [names addObject:name];
        }
        free(methods);
    }
    CHLog(@"Hàm của %@: %@", [object class], [names componentsJoinedByString:@", "]);
}

NSString *CHAppName(NSString *bundleID) {
    Class proxyClass = objc_getClass("LSApplicationProxy");
    SEL selector = NSSelectorFromString(@"applicationProxyForIdentifier:");
    if (bundleID && [proxyClass respondsToSelector:selector]) {
        id proxy = ((id (*)(id, SEL, id))objc_msgSend)(proxyClass, selector, bundleID);
        NSString *name = CHString(CHGet(proxy, @"localizedName"));
        if (name) return name;
    }
    return bundleID ?: @"";
}

UIImage *CHAppIcon(NSString *bundleID) {
    SEL selector = NSSelectorFromString(@"_applicationIconImageForBundleIdentifier:format:scale:");
    UIImage *icon = nil;
    if (bundleID && [UIImage respondsToSelector:selector]) {
        icon = ((UIImage *(*)(id, SEL, id, int, CGFloat))objc_msgSend)(UIImage.class, selector, bundleID, 2, UIScreen.mainScreen.scale);
    }
    return [icon isKindOfClass:UIImage.class] ? icon : [UIImage systemImageNamed:@"message.fill"];
}

void CHOpenApp(NSString *bundleID) {
    if (!bundleID) return;
    @try {
        id service = CHGet((id)objc_getClass("FBSSystemService"), @"sharedService");
        SEL open = NSSelectorFromString(@"openApplication:options:withResult:");
        if ([service respondsToSelector:open] && [service methodSignatureForSelector:open].numberOfArguments == 5) {
            void (^result)(NSError *) = ^(NSError *error) { if (error) CHLog(@"Mở %@ lỗi: %@", bundleID, error); };
            ((void (*)(id, SEL, id, id, id))objc_msgSend)(service, open, bundleID, @{}, result);
            return;
        }
        id workspace = CHGet((id)objc_getClass("LSApplicationWorkspace"), @"defaultWorkspace");
        SEL simple = NSSelectorFromString(@"openApplicationWithBundleID:");
        if ([workspace respondsToSelector:simple]) ((BOOL (*)(id, SEL, id))objc_msgSend)(workspace, simple, bundleID);
        else CHLog(@"THIẾU: không có hàm mở app");
    } @catch (NSException *exception) {
        CHLog(@"Mở %@ lỗi: %@", bundleID, exception);
    }
}

void CHWakeApp(NSString *bundleID) {
    void *handle = dlopen("/System/Library/PrivateFrameworks/FrontBoardServices.framework/FrontBoardServices", RTLD_LAZY);
    NSString *const __unsafe_unretained *key = handle ? (NSString *const __unsafe_unretained *)dlsym(handle, "FBSOpenApplicationOptionKeyActivateSuspended") : NULL;
    id service = CHGet((id)objc_getClass("FBSSystemService"), @"sharedService");
    SEL open = NSSelectorFromString(@"openApplication:options:withResult:");
    if (!key || !*key || ![service respondsToSelector:open] || [service methodSignatureForSelector:open].numberOfArguments != 5) {
        CHLog(@"THIẾU: không đánh thức được app ở nền");
        return;
    }
    void (^result)(NSError *) = ^(NSError *error) { if (error) CHLog(@"Đánh thức %@ lỗi: %@", bundleID, error); };
    ((void (*)(id, SEL, id, id, id))objc_msgSend)(service, open, bundleID, @{*key: @YES}, result);
}

// CFUserNotification có trên iOS nhưng không có trong SDK, nên tìm lúc chạy. Cách làm lấy từ CopyHTPN (MVTextPrompt).
NSString *const CHPromptPlaceholder = @"Nhập tin nhắn\u200B";

@implementation CHPrompt {
    CFTypeRef _note;
    BOOL _cancelled;
}

+ (instancetype)askTitle:(NSString *)title message:(NSString *)message text:(NSString *)text completion:(void (^)(NSString *))completion {
    CHPrompt *prompt = [CHPrompt new];
    CFTypeRef (*create)(CFAllocatorRef, CFTimeInterval, CFOptionFlags, SInt32 *, CFDictionaryRef) = dlsym(RTLD_DEFAULT, "CFUserNotificationCreate");
    SInt32 (*receive)(CFTypeRef, CFTimeInterval, CFOptionFlags *) = dlsym(RTLD_DEFAULT, "CFUserNotificationReceiveResponse");
    CFStringRef (*value)(CFTypeRef, CFStringRef, CFIndex) = dlsym(RTLD_DEFAULT, "CFUserNotificationGetResponseValue");
    if (!create || !receive || !value) {
        CHLog(@"THIẾU: không có ô nhập hệ thống");
        dispatch_async(dispatch_get_main_queue(), ^{ completion(nil); });
        return prompt;
    }
    NSDictionary *info = @{@"AlertHeader": title ?: @"", @"AlertMessage": message ?: @"", @"DefaultButtonTitle": @"Gửi", @"AlternateButtonTitle": @"Huỷ",
                           @"TextFieldTitles": @[CHPromptPlaceholder], @"TextFieldValues": @[text ?: @""]};
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        SInt32 error = 0;
        CFTypeRef note = create(kCFAllocatorDefault, 0, 0, &error, (__bridge CFDictionaryRef)info);
        NSString *typed = nil;
        if (note && error == 0) {
            BOOL stop;
            @synchronized (prompt) {
                prompt->_note = note;
                stop = prompt->_cancelled;
            }
            if (stop) [prompt cancel];
            CFOptionFlags flags = 3;
            receive(note, 0, &flags);       // đợi tới khi bấm nút hoặc bị huỷ
            CFStringRef found = (flags & 3) == 0 ? value(note, CFSTR("TextFieldValues"), 0) : NULL;
            typed = found ? [(__bridge NSString *)found copy] : nil;
            @synchronized (prompt) { prompt->_note = NULL; }
        }
        if (note) CFRelease(note);
        dispatch_async(dispatch_get_main_queue(), ^{ completion(typed); });
    });
    return prompt;
}

- (void)cancel {
    SInt32 (*stop)(CFTypeRef) = dlsym(RTLD_DEFAULT, "CFUserNotificationCancel");
    @synchronized (self) {
        _cancelled = YES;
        if (_note && stop) stop(_note);
    }
}

@end

#pragma mark - Cài đặt

static BOOL sEnabled = YES;
static CGFloat sSize = 58;
static NSInteger sTheme = 3;
static NSSet<NSString *> *sApps;
static BOOL sHistory = YES, sUsers = YES, sGroups = YES, sNewGroupsOff = NO;
static NSDictionary *sRules;
static NSMutableDictionary<NSString *, NSDictionary *> *sChats;

@implementation CHPrefs

+ (id)valueFor:(NSString *)key {
    return CFBridgingRelease(CFPreferencesCopyAppValue((__bridge CFStringRef)key, (__bridge CFStringRef)kDomain));
}

+ (BOOL)flag:(NSString *)key fallback:(BOOL)fallback {
    id value = [self valueFor:key];
    return [value isKindOfClass:NSNumber.class] ? [value boolValue] : fallback;
}

+ (void)reload {
    CFPreferencesAppSynchronize((__bridge CFStringRef)kDomain);
    sEnabled = [self flag:@"enabled" fallback:YES];
    id size = [self valueFor:@"size"];
    sSize = [size isKindOfClass:NSNumber.class] ? MIN(MAX([size doubleValue], 44), 76) : 58;

    id theme = [self valueFor:@"theme"];
    sTheme = [theme respondsToSelector:@selector(integerValue)] ? MIN(MAX([theme integerValue], 0), 3) : 3;

    sHistory = [self flag:@"history" fallback:YES];
    sUsers = [self flag:@"users" fallback:YES];
    sGroups = [self flag:@"groups" fallback:YES];
    sNewGroupsOff = [self flag:@"newGroupsOff" fallback:NO];
    id rules = [self valueFor:@"rules"];
    sRules = [rules isKindOfClass:NSDictionary.class] ? rules : @{};
    if (!sChats) {
        sChats = [NSMutableDictionary dictionary];
        id chats = [self valueFor:@"chats"];
        if ([chats isKindOfClass:NSDictionary.class]) for (NSString *key in chats) {
            NSDictionary *info = [chats objectForKey:key];
            if ([info isKindOfClass:NSDictionary.class]) sChats[key] = info;
        }
    }

    [self fixOldGroupNames];

    NSMutableSet *apps = [NSMutableSet set];
    if ([self flag:@"zalo" fallback:YES]) [apps addObject:@"vn.com.vng.zingalo"];
    if ([self flag:@"messenger" fallback:YES]) [apps addObject:@"com.facebook.Messenger"];
    if ([self flag:@"telegram" fallback:NO]) [apps addObject:@"ph.telegra.Telegraph"];
    if ([self flag:@"sms" fallback:NO]) [apps addObject:@"com.apple.MobileSMS"];
    if ([self flag:@"whatsapp" fallback:NO]) [apps addObject:@"net.whatsapp.WhatsApp"];
    NSCharacterSet *separators = [NSCharacterSet characterSetWithCharactersInString:@", ;\n"];
    for (NSString *item in [CHString([self valueFor:@"extra"]) componentsSeparatedByCharactersInSet:separators]) {
        if (item.length) [apps addObject:item];
    }
    sApps = apps.copy;
}

+ (BOOL)enabled { return sEnabled; }
+ (NSInteger)theme { return sTheme; }
+ (CGFloat)bubbleSize { return sSize; }
+ (BOOL)savesHistory { return sHistory; }
+ (BOOL)showsUsers { return sUsers; }
+ (BOOL)showsGroups { return sGroups; }

+ (BOOL)allowsChat:(NSString *)key group:(BOOL)group {
    if (group ? !sGroups : !sUsers) return NO;
    id rule = key ? sRules[key] : nil;
    if ([rule isKindOfClass:NSNumber.class]) return [rule boolValue];
    return !(group && sNewGroupsOff);
}

// Bản trước lưu nhóm Zalo là "Nhóm: tên". Đổi về đúng tên để khớp với trong app.
+ (void)fixOldGroupNames {
    NSString *old = @"vn.com.vng.zingalo|Nhóm: ", *app = @"vn.com.vng.zingalo|";
    BOOL chats = NO, rules = NO;
    for (NSString *key in sChats.allKeys) {
        if (![key hasPrefix:old]) continue;
        NSString *name = [key substringFromIndex:old.length];
        NSMutableDictionary *info = sChats[key].mutableCopy;
        info[@"n"] = name;
        info[@"g"] = @YES;
        sChats[[app stringByAppendingString:name]] = info;
        [sChats removeObjectForKey:key];
        chats = YES;
    }
    NSMutableDictionary *fixed = sRules.mutableCopy;
    for (NSString *key in sRules) {
        if (![key isKindOfClass:NSString.class] || ![key hasPrefix:old]) continue;
        fixed[[app stringByAppendingString:[key substringFromIndex:old.length]]] = sRules[key];
        [fixed removeObjectForKey:key];
        rules = YES;
    }
    if (chats) [self save:sChats.copy forKey:@"chats"];
    if (rules) {
        sRules = fixed.copy;
        [self save:sRules forKey:@"rules"];
    }
}

+ (void)save:(id)value forKey:(NSString *)key {
    CFPreferencesSetAppValue((__bridge CFStringRef)key, (__bridge CFPropertyListRef)value, (__bridge CFStringRef)kDomain);
    CFPreferencesAppSynchronize((__bridge CFStringRef)kDomain);
}

+ (void)setRule:(BOOL)allowed forChat:(NSString *)key {
    if (!key) return;
    NSMutableDictionary *rules = sRules.mutableCopy ?: [NSMutableDictionary dictionary];
    rules[key] = @(allowed);
    sRules = rules.copy;
    [self save:sRules forKey:@"rules"];
}

+ (NSArray<NSString *> *)blockedChats {
    NSMutableArray *keys = [NSMutableArray array];
    for (NSString *key in sRules) if ([sRules[key] isKindOfClass:NSNumber.class] && ![sRules[key] boolValue]) [keys addObject:key];
    return keys;
}

+ (NSNumber *)groupOfChat:(NSString *)key {
    id group = sChats[key][@"g"];
    return [group isKindOfClass:NSNumber.class] ? group : nil;
}

+ (NSInteger)countNamePrefix:(NSString *)key {
    id count = sChats[key][@"p"];
    return [count isKindOfClass:NSNumber.class] ? [count integerValue] : 0;
}

+ (void)rememberChat:(NSString *)key app:(NSString *)app name:(NSString *)name group:(NSNumber *)group prefix:(BOOL)prefix {
    if (!key || !app || !name) return;
    NSMutableDictionary *info = [NSMutableDictionary dictionaryWithDictionary:@{@"a": app, @"n": name}];
    NSNumber *known = group ?: [self groupOfChat:key];
    if (known) info[@"g"] = known;
    // Hai tin liền có dạng "Tên: nội dung" là đủ để đoán là nhóm, và giữ luôn kết luận đó.
    NSInteger count = [self countNamePrefix:key];
    info[@"p"] = @(prefix ? MIN(count + 1, 2) : group || count >= 2 ? count : 0);
    info[@"d"] = @((NSInteger)(NSDate.date.timeIntervalSince1970 / 86400));
    if ([sChats[key] isEqual:info]) return;
    sChats[key] = info;
    if (sChats.count > 300) {
        NSArray *old = [sChats keysSortedByValueUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) { return [a[@"d"] compare:b[@"d"]]; }];
        [sChats removeObjectForKey:old.firstObject];
    }
    static BOOL scheduled;
    if (scheduled) return;
    scheduled = YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        scheduled = NO;
        [self save:sChats.copy forKey:@"chats"];
    });
}

+ (BOOL)allowsApp:(NSString *)bundleID { return bundleID && [sApps containsObject:bundleID]; }

@end
