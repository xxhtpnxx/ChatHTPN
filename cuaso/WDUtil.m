#import "WDUtil.h"
#import <objc/message.h>
#import <objc/runtime.h>
#import <substrate.h>

static NSString *const kLog = @"/var/mobile/Library/Preferences/ChatHTPNCuaSo.log";
#define WD_DOMAIN CFSTR("com.htpn.chathtpncuaso")

static NSMethodSignature *WDSignature(id object, SEL selector, NSUInteger arguments) {
    if (!object || ![object respondsToSelector:selector]) return nil;
    NSMethodSignature *signature = [object methodSignatureForSelector:selector];
    return signature.numberOfArguments == arguments + 2 ? signature : nil;
}

id WDGet(id object, NSString *name) {
    SEL selector = NSSelectorFromString(name);
    NSMethodSignature *signature = WDSignature(object, selector, 0);
    if (!signature || signature.methodReturnType[0] != '@') return nil;
    return ((id (*)(id, SEL))objc_msgSend)(object, selector);
}

BOOL WDFlag(id object, NSString *name, BOOL fallback) {
    SEL selector = NSSelectorFromString(name);
    NSMethodSignature *signature = WDSignature(object, selector, 0);
    if (!signature) return fallback;
    char type = signature.methodReturnType[0];
    if (type != 'B' && type != 'c') return fallback;
    return ((BOOL (*)(id, SEL))objc_msgSend)(object, selector);
}

void WDSetFlag(id object, NSString *name, BOOL value) {
    SEL selector = NSSelectorFromString(name);
    NSMethodSignature *signature = WDSignature(object, selector, 1);
    if (!signature) return;
    char type = [signature getArgumentTypeAtIndex:2][0];
    if (type == 'B' || type == 'c') ((void (*)(id, SEL, BOOL))objc_msgSend)(object, selector, value);
}

void WDCall(id object, NSString *name) {
    SEL selector = NSSelectorFromString(name);
    if (WDSignature(object, selector, 0)) ((void (*)(id, SEL))objc_msgSend)(object, selector);
}

BOOL WDHook(const char *className, NSString *name, unsigned int arguments, IMP hook, void *original) {
    Class cls = objc_getClass(className);
    SEL selector = NSSelectorFromString(name);
    Method method = cls ? class_getInstanceMethod(cls, selector) : NULL;
    if (!method || method_getNumberOfArguments(method) != arguments + 2) {
        WDLog(@"THIẾU: -[%s %@]", className, name);
        return NO;
    }
    MSHookMessageEx(cls, selector, hook, (IMP *)original);
    return YES;
}

static dispatch_queue_t WDLogQueue(void) {
    static dispatch_queue_t queue;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ queue = dispatch_queue_create("com.htpn.chathtpncuaso.log", DISPATCH_QUEUE_SERIAL); });
    return queue;
}

// Ghi ngay ra đĩa để còn dòng cuối cùng nếu SpringBoard sập.
void WDLog(NSString *format, ...) {
    va_list args;
    va_start(args, format);
    NSString *text = [[NSString alloc] initWithFormat:format arguments:args];
    va_end(args);
    NSLog(@"[ChatHTPNCuaSo] %@", text);
    dispatch_sync(WDLogQueue(), ^{
        static NSDateFormatter *formatter;
        if (!formatter) {
            formatter = [NSDateFormatter new];
            formatter.dateFormat = @"dd/MM HH:mm:ss.SSS";
        }
        NSFileManager *files = NSFileManager.defaultManager;
        if ([files attributesOfItemAtPath:kLog error:nil].fileSize > 150 * 1024) [files removeItemAtPath:kLog error:nil];
        if (![files fileExistsAtPath:kLog]) [files createFileAtPath:kLog contents:nil attributes:nil];
        NSFileHandle *handle = [NSFileHandle fileHandleForWritingAtPath:kLog];
        [handle seekToEndReturningOffset:nil error:nil];
        NSString *line = [NSString stringWithFormat:@"%@  %@\n", [formatter stringFromDate:NSDate.date], text];
        [handle writeData:[line dataUsingEncoding:NSUTF8StringEncoding] error:nil];
        [handle closeAndReturnError:nil];
    });
}

NSString *WDLogText(void) {
    __block NSString *text = nil;
    dispatch_sync(WDLogQueue(), ^{ text = [NSString stringWithContentsOfFile:kLog encoding:NSUTF8StringEncoding error:nil]; });
    return text.length > 20000 ? [text substringFromIndex:text.length - 20000] : text;
}

NSString *WDFrontmostApp(void) {
    id springboard = UIApplication.sharedApplication;
    if (WDFlag(springboard, @"isShowingHomescreen", NO)) return nil;
    id app = WDGet(springboard, @"_accessibilityFrontMostApplication");
    id identifier = WDGet(app, @"bundleIdentifier");
    return [identifier isKindOfClass:NSString.class] ? identifier : nil;
}

BOOL WDEnabled(void) {
    CFPreferencesAppSynchronize(WD_DOMAIN);
    id value = CFBridgingRelease(CFPreferencesCopyAppValue(CFSTR("enabled"), WD_DOMAIN));
    return [value isKindOfClass:NSNumber.class] && [value boolValue];
}

void WDSetEnabled(BOOL enabled) {
    CFPreferencesSetAppValue(CFSTR("enabled"), enabled ? kCFBooleanTrue : kCFBooleanFalse, WD_DOMAIN);
    CFPreferencesAppSynchronize(WD_DOMAIN);
}

double WDNumber(NSString *key, double fallback) {
    id value = CFBridgingRelease(CFPreferencesCopyAppValue((__bridge CFStringRef)key, WD_DOMAIN));
    return [value isKindOfClass:NSNumber.class] ? [value doubleValue] : fallback;
}

void WDSetNumber(NSString *key, double value) {
    CFPreferencesSetAppValue((__bridge CFStringRef)key, (__bridge CFNumberRef)@(value), WD_DOMAIN);
    CFPreferencesAppSynchronize(WD_DOMAIN);
}

BOOL WDEnabledCached(void) {
    return WDNumber(@"enabled", 0) != 0;
}

NSArray<NSString *> *WDStrings(NSString *key) {
    id value = CFBridgingRelease(CFPreferencesCopyAppValue((__bridge CFStringRef)key, WD_DOMAIN));
    if (![value isKindOfClass:NSArray.class]) return nil;
    for (id item in value) if (![item isKindOfClass:NSString.class]) return nil;
    return value;
}

void WDSetStrings(NSString *key, NSArray<NSString *> *values) {
    CFPreferencesSetAppValue((__bridge CFStringRef)key, (__bridge CFArrayRef)[values copy], WD_DOMAIN);
    CFPreferencesAppSynchronize(WD_DOMAIN);
}

static id WDApplication(NSString *bundleID) {
    id controller = WDGet((id)NSClassFromString(@"SBApplicationController"), @"sharedInstance");
    SEL find = NSSelectorFromString(@"applicationWithBundleIdentifier:");
    return [controller respondsToSelector:find] ? ((id (*)(id, SEL, id))objc_msgSend)(controller, find, bundleID) : nil;
}

NSString *WDAppName(NSString *bundleID) {
    id name = WDGet(WDApplication(bundleID), @"displayName");
    return [name isKindOfClass:NSString.class] && [name length] ? name : nil;
}

UIImage *WDAppIcon(NSString *bundleID) {
    static NSCache *cache;
    if (!cache) cache = [NSCache new];
    UIImage *image = [cache objectForKey:bundleID];
    SEL icon = NSSelectorFromString(@"_applicationIconImageForBundleIdentifier:format:scale:");
    if (!image && [UIImage respondsToSelector:icon]) {
        image = ((UIImage *(*)(id, SEL, id, int, CGFloat))objc_msgSend)(UIImage.class, icon, bundleID, 2, UIScreen.mainScreen.scale);
        if (image) [cache setObject:image forKey:bundleID];
    }
    return image;
}

NSInteger WDAppBadge(NSString *bundleID) {
    id value = WDGet(WDApplication(bundleID), @"badgeValue");
    if ([value isKindOfClass:NSNumber.class] || [value isKindOfClass:NSString.class]) return MAX(0, [value integerValue]);
    return 0;
}

NSArray<NSDictionary *> *WDInstalledApps(void) {
    NSMutableArray *result = [NSMutableArray array];
    id workspace = WDGet((id)NSClassFromString(@"LSApplicationWorkspace"), @"defaultWorkspace");
    id proxies = WDGet(workspace, @"allInstalledApplications") ?: WDGet(workspace, @"allApplications");
    if (![proxies isKindOfClass:NSArray.class]) return result;
    for (id proxy in proxies) {
        NSString *identifier = WDGet(proxy, @"applicationIdentifier"), *type = WDGet(proxy, @"applicationType");
        if (![identifier isKindOfClass:NSString.class]) continue;
        if (![type isEqual:@"User"] && ![type isEqual:@"System"]) continue;
        NSArray *tags = WDGet(proxy, @"appTags");
        if ([tags isKindOfClass:NSArray.class] && ([tags containsObject:@"hidden"] || [tags containsObject:@"SBAppTagHidden"])) continue;
        id app = WDApplication(identifier);
        NSString *name = WDAppName(identifier);
        if (!app || !name || WDFlag(WDGet(app, @"info"), @"isLaunchProhibited", NO)) continue;
        [result addObject:@{@"id": identifier, @"name": name}];
    }
    return result;
}
