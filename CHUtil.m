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

NSString *CHFrontmostApp(void) {
    return CHString(CHGet(CHGet(UIApplication.sharedApplication, @"_accessibilityFrontMostApplication"), @"bundleIdentifier"));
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

#pragma mark - Cài đặt

static BOOL sEnabled = YES;
static CGFloat sSize = 58;
static NSInteger sTheme = 0;
static NSSet<NSString *> *sApps;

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
    sTheme = [theme respondsToSelector:@selector(integerValue)] ? MIN(MAX([theme integerValue], 0), 2) : 0;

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
+ (BOOL)allowsApp:(NSString *)bundleID { return bundleID && [sApps containsObject:bundleID]; }

@end
