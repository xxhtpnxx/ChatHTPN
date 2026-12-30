#import "CHStore.h"
#import "CHUtil.h"
#import "CHFaceFile.h"
#import <objc/message.h>
#import <objc/runtime.h>
#import <notify.h>
#import <UserNotifications/UserNotifications.h>

static NSString *const kTestApp = @"com.htpn.chathtpn.test";
static const NSUInteger kMaxChats = 12, kMaxMessages = 500;

@implementation CHMessage
@end

#pragma mark - Hành động của thông báo

static void CHCollectActions(id value, NSMutableArray *result, int depth) {
    if (!value || depth > 3) return;
    if ([value isKindOfClass:NSDictionary.class]) {
        for (id item in [value allValues]) CHCollectActions(item, result, depth + 1);
    } else if ([value isKindOfClass:NSArray.class]) {
        for (id item in value) CHCollectActions(item, result, depth + 1);
    } else if (![result containsObject:value]) {
        [result addObject:value];
    }
}

static NSArray *CHActions(id request) {
    NSMutableArray *actions = [NSMutableArray array];
    CHCollectActions(CHGet(request, @"supplementaryActions"), actions, 0);
    CHCollectActions(CHGet(request, @"inlineAction"), actions, 0);
    return actions;
}

// behavior 1 là hành động có ô nhập chữ.
static id CHReplyAction(id request) {
    for (id action in CHActions(request)) {
        if (CHGetInteger(action, @"behavior", 0) == 1) return action;
    }
    return nil;
}

static BOOL CHRun(id action, NSDictionary *parameters, void (^completion)(BOOL)) {
    id runner = CHGet(action, @"actionRunner");
    void (^done)(BOOL) = [completion copy];
    NSString *origin = @"BulletinDestinationBanner";
    @try {
        SEL modern = NSSelectorFromString(@"executeAction:fromOrigin:endpoint:withParameters:completion:");
        if ([runner respondsToSelector:modern] && [runner methodSignatureForSelector:modern].numberOfArguments == 7) {
            ((void (*)(id, SEL, id, id, id, id, id))objc_msgSend)(runner, modern, action, origin, nil, parameters, done);
            return YES;
        }
        SEL older = NSSelectorFromString(@"executeAction:fromOrigin:withParameters:completion:");
        if ([runner respondsToSelector:older] && [runner methodSignatureForSelector:older].numberOfArguments == 6) {
            ((void (*)(id, SEL, id, id, id, id))objc_msgSend)(runner, older, action, origin, parameters, done);
            return YES;
        }
        CHLog(@"THIẾU: action=%@ runner=%@", [action class], [runner class]);
    } @catch (NSException *exception) {
        CHLog(@"Chạy action lỗi: %@", exception);
    }
    return NO;
}

@implementation CHChat
- (instancetype)init {
    if ((self = [super init])) _messages = [NSMutableArray array];
    return self;
}
- (BOOL)canReply {
    return [self.app isEqualToString:kTestApp] || CHReplyAction(self.request) != nil;
}
@end

#pragma mark - Ảnh đại diện

static UIImage *CHInitialsAvatar(NSString *title) {
    NSMutableString *initials = [NSMutableString string];
    for (NSString *word in [title componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceCharacterSet]) {
        if (word.length == 0) continue;
        NSString *first = [word substringWithRange:[word rangeOfComposedCharacterSequenceAtIndex:0]];
        if (initials.length == 0) [initials appendString:first];
        else { [initials appendString:first]; break; }
    }
    NSUInteger hash = 5381;
    for (NSUInteger i = 0; i < title.length; i++) hash = hash * 33 + [title characterAtIndex:i];
    UIColor *color = [UIColor colorWithHue:(hash % 360) / 360.0 saturation:0.6 brightness:0.72 alpha:1];
    CGRect box = CGRectMake(0, 0, 80, 80);
    return [[[UIGraphicsImageRenderer alloc] initWithSize:box.size] imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [color setFill];
        [context fillRect:box];
        NSDictionary *style = @{NSFontAttributeName: [UIFont systemFontOfSize:32 weight:UIFontWeightSemibold],
                                NSForegroundColorAttributeName: UIColor.whiteColor};
        NSString *text = initials.length ? initials.uppercaseString : @"?";
        CGSize size = [text sizeWithAttributes:style];
        [text drawAtPoint:CGPointMake((80 - size.width) / 2, (80 - size.height) / 2) withAttributes:style];
    }];
}

static id CHUserInfo(id request) {
    id notification = CHGet(request, @"userNotification");
    id info = CHGet(CHGet(CHGet(notification, @"request"), @"content"), @"userInfo");
    return [info isKindOfClass:NSDictionary.class] ? info : nil;
}

static NSArray *CHContexts(id request) {
    NSMutableArray *contexts = [NSMutableArray array];
    id notification = CHGet(request, @"userNotification");
    id owners[] = {CHGet(request, @"content"), CHGet(request, @"bulletin"), CHGet(CHGet(notification, @"request"), @"content")};
    for (int i = 0; i < 3; i++) {
        id context = CHGet(owners[i], @"communicationContext");
        if (context) [contexts addObject:context];
    }
    return contexts;
}

// Ảnh đính kèm thông báo, nếu app có gửi.
static UIImage *CHAttachedPicture(id request) {
    id content = CHGet(CHGet(CHGet(request, @"userNotification"), @"request"), @"content");
    NSArray *attachments = CHGet(content, @"attachments");
    if (![attachments isKindOfClass:NSArray.class]) return nil;
    for (id item in attachments) {
        NSURL *url = CHGet(item, @"URL");
        if (![url isKindOfClass:NSURL.class] || !url.isFileURL) continue;
        UIImage *image = [UIImage imageWithContentsOfFile:url.path];
        CHLog(@"  tệp đính kèm %@: đọc được=%d", url.pathExtension, image != nil);
        if (image) return image;
    }
    return nil;
}

static UIImage *CHSenderAvatar(id request) {
    for (id context in CHContexts(request)) {
        id owners[] = {context, CHGet(context, @"sender")};
        for (int i = 0; i < 2; i++) for (NSString *name in @[@"contentURL", @"imageURL"]) {
            NSURL *url = CHGet(owners[i], name);
            if (![url isKindOfClass:NSURL.class] || !url.isFileURL) continue;
            UIImage *image = [UIImage imageWithContentsOfFile:url.path];
            if (image) return image;
        }
    }
    return nil;
}

// Ảnh đã lưu từ Zalo/Messenger, hoặc ảnh khách trong thư mục chung của ZaloHTPN và MessHTPN.
static UIImage *CHSavedFace(NSString *app, NSString *name) {
    UIImage *image = [UIImage imageWithContentsOfFile:CHFacePath(app, name)];
    if (image) return image;
    NSString *kind = [app isEqualToString:@"vn.com.vng.zingalo"] ? @"zalo" : [app isEqualToString:@"com.facebook.Messenger"] ? @"mess" : nil;
    if (!kind) return nil;
    NSString *folder = @"/var/jb/var/mobile/Documents/HTPN-Chung";
    NSData *data = [NSData dataWithContentsOfFile:[folder stringByAppendingFormat:@"/%@.json", kind]];
    NSDictionary *root = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
    NSArray *people = [root isKindOfClass:NSDictionary.class] ? root[@"customers"] : nil;
    if (![people isKindOfClass:NSArray.class]) return nil;
    NSString *wanted = CHFacePath(app, name);       // so theo cùng một cách chuẩn hóa tên
    for (NSDictionary *person in people) {
        if (![person isKindOfClass:NSDictionary.class]) continue;
        NSString *chat = CHString(person[@"chat"]), *file = CHString(person[@"avatar"]);
        if (!chat || !file || ![CHFacePath(app, chat) isEqualToString:wanted]) continue;
        image = [UIImage imageWithContentsOfFile:[folder stringByAppendingFormat:@"/%@-anh/%@", kind, file.lastPathComponent]];
        if (image) return image;
    }
    return nil;
}

static BOOL CHTrustedHost(NSString *host) {
    for (NSString *domain in @[@"zadn.vn", @"zalo.me", @"zaloapp.com", @"zdn.vn", @"fbcdn.net", @"fbsbx.com"]) {
        if ([host isEqualToString:domain] || [host hasSuffix:[@"." stringByAppendingString:domain]]) return YES;
    }
    return NO;
}

// Tìm link ảnh đại diện trong dữ liệu đi kèm thông báo, chỉ nhận máy chủ ảnh của Zalo và Facebook.
static NSURL *CHLinkIn(id value, NSString *key, int depth, NSString *good, NSString *bad) {
    if (depth > 6) return nil;
    if ([value isKindOfClass:NSDictionary.class]) {
        for (id name in value) {
            NSURL *url = CHLinkIn([value objectForKey:name], [name description], depth + 1, good, bad);
            if (url) return url;
        }
    } else if ([value isKindOfClass:NSArray.class]) {
        for (id item in value) {
            NSURL *url = CHLinkIn(item, key, depth + 1, good, bad);
            if (url) return url;
        }
    } else if ([value isKindOfClass:NSString.class] && [value length] < 20000) {
        if ([value hasPrefix:@"{"] || [value hasPrefix:@"["]) {
            id inner = [NSJSONSerialization JSONObjectWithData:[value dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
            return inner ? CHLinkIn(inner, key, depth + 1, good, bad) : nil;
        }
        if (![value hasPrefix:@"https://"]) return nil;
        NSURL *url = [NSURL URLWithString:value];
        if (!url.host || !CHTrustedHost(url.host.lowercaseString)) return nil;
        NSString *hint = [NSString stringWithFormat:@"%@ %@", key, url.host].lowercaseString;
        if (bad && [hint rangeOfString:bad options:NSRegularExpressionSearch].location != NSNotFound) return nil;
        if ([hint rangeOfString:good options:NSRegularExpressionSearch].location != NSNotFound) return url;
    }
    return nil;
}

static NSURL *CHFaceLink(id value) { return CHLinkIn(value, @"", 0, @"ava|profile|sender|pic|icon", nil); }
static NSURL *CHPictureLink(id value) { return CHLinkIn(value, @"", 0, @"photo|image|img|thumb|media|href|attach|preview|sticker", @"ava|profile|sender|icon"); }

// Ghi tên các trường (không ghi giá trị) để biết app gửi gì kèm thông báo. Mỗi app một lần.
static void CHKeys(id value, NSString *path, NSMutableArray *out, int depth) {
    if (depth > 4 || out.count > 60) return;
    if ([value isKindOfClass:NSDictionary.class]) {
        for (id name in value) CHKeys([value objectForKey:name], [path stringByAppendingFormat:@"/%@", name], out, depth + 1);
    } else {
        [out addObject:[NSString stringWithFormat:@"%@:%@", path, [value isKindOfClass:NSString.class] ? @"chữ" : NSStringFromClass([value class])]];
    }
}

static void CHDescribe(id request, NSString *app) {
    static NSMutableSet *seen;
    if (!seen) seen = [NSMutableSet set];
    if ([seen containsObject:app]) return;
    [seen addObject:app];
    NSMutableArray *keys = [NSMutableArray array];
    CHKeys(CHUserInfo(request), @"", keys, 0);
    CHLog(@"%@ gửi kèm: %@", app, [keys componentsJoinedByString:@", "]);
    NSMutableArray *objects = [NSMutableArray arrayWithObject:CHGet(request, @"content") ?: @""];
    for (id context in CHContexts(request)) {
        [objects addObject:context];
        id sender = CHGet(context, @"sender");
        if (sender) [objects addObject:sender];
    }
    for (id object in objects) {
        NSMutableArray *names = [NSMutableArray array];
        for (Class c = object_getClass(object); c && c != NSObject.class; c = class_getSuperclass(c)) {
            unsigned int count = 0;
            Method *methods = class_copyMethodList(c, &count);
            for (unsigned int i = 0; i < count; i++) {
                NSString *name = NSStringFromSelector(method_getName(methods[i]));
                if (method_getNumberOfArguments(methods[i]) == 2 && [name rangeOfString:@"image|icon|avatar|url|attach|photo" options:NSRegularExpressionSearch | NSCaseInsensitiveSearch].location != NSNotFound) {
                    [names addObject:[NSString stringWithFormat:@"%@=%@", name, NSStringFromClass([CHGet(object, name) class]) ?: @"nil"]];
                }
            }
            free(methods);
        }
        CHLog(@"  %@: %@", [object class], [names componentsJoinedByString:@", "]);
    }
}

// Tên người ở đầu tin, kiểu thông báo nhóm "Tên: nội dung". nil nếu không giống tên người.
static NSString *CHNamePrefix(NSString *text) {
    NSRange colon = [text rangeOfString:@": "];
    if (colon.location == NSNotFound || colon.location == 0 || colon.location > 40 || NSMaxRange(colon) >= text.length) return nil;
    NSString *name = [text substringToIndex:colon.location];
    if ([name rangeOfString:@"[\\n,.!?/]|https?" options:NSRegularExpressionSearch].location != NSNotFound) return nil;
    return [name componentsSeparatedByString:@" "].count <= 6 ? name : nil;
}

#pragma mark - Kho

@implementation CHStore {
    NSMutableArray<CHChat *> *_chats;
    NSString *_askID;
    void (^_askDone)(BOOL ok);
}

+ (instancetype)shared {
    static CHStore *shared;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ shared = [CHStore new]; });
    return shared;
}

- (instancetype)init {
    if ((self = [super init])) _chats = [NSMutableArray array];
    return self;
}

- (NSArray<CHChat *> *)chats { return _chats.copy; }

- (NSInteger)unread {
    NSInteger total = 0;
    for (CHChat *chat in _chats) total += chat.unread;
    return total;
}

- (void)changed:(CHChat *)incoming {
    if (self.onChange) self.onChange(incoming);
}

- (NSString *)textOf:(id)request {
    // Tôn trọng Cài đặt > Thông báo > Hiện bản xem trước > Không bao giờ.
    if (CHGetInteger(CHGet(request, @"options"), @"contentPreviewSetting", 0) == 2) return @"Tin nhắn mới";
    return CHString(CHGet(CHGet(request, @"content"), @"message")) ?: @"Tin nhắn mới";
}

- (void)receive:(id)request {
    NSString *app = CHString(CHGet(request, @"sectionIdentifier"));
    if (!CHPrefs.enabled || ![CHPrefs allowsApp:app]) return;

    // Sau respring iOS đăng lại thông báo cũ, bỏ qua.
    NSDate *date = CHGet(request, @"timestamp");
    if (![date isKindOfClass:NSDate.class]) date = [NSDate date];
    if (-date.timeIntervalSinceNow > 90) return;

    id content = CHGet(request, @"content");
    BOOL hidden = CHGetInteger(CHGet(request, @"options"), @"contentPreviewSetting", 0) == 2;
    NSString *title = (hidden ? nil : CHString(CHGet(content, @"title"))) ?: CHAppName(app);
    NSString *group = hidden ? nil : CHString(CHGet(content, @"subtitle"));
    NSString *identifier = CHString(CHGet(request, @"notificationIdentifier"));
    NSString *name = CHCleanName(group ?: title);
    // Zalo ghi nhóm là "Nhóm: tên nhóm", trong app chỉ có tên nhóm.
    BOOL named = NO;
    if (!hidden && !group) for (NSString *mark in @[@"Nhóm: ", @"Group: "]) {
        if (![name hasPrefix:mark] || name.length <= mark.length) continue;
        name = [name substringFromIndex:mark.length];
        named = YES;
        break;
    }
    NSString *key = [NSString stringWithFormat:@"%@|%@", app, name];

    CHChat *chat = nil;
    for (CHChat *item in _chats) if ([item.key isEqualToString:key]) { chat = item; break; }
    if (chat && identifier) {
        for (CHMessage *old in chat.messages) if ([old.identifier isEqualToString:identifier]) {
            [self modify:request];
            return;
        }
    }
    if (!chat) {
        chat = [CHChat new];
        chat.key = key;
        chat.app = app;
        chat.title = name;
        chat.avatar = CHInitialsAvatar(name);
    }
    CHMessage *message = [CHMessage new];
    message.identifier = identifier;
    message.sender = group ? title : nil;
    message.text = [self textOf:request];
    message.date = date;

    NSString *prefix = hidden || group ? nil : CHNamePrefix(message.text);
    if (!hidden) [CHPrefs rememberChat:key app:app name:name group:group || named ? @YES : nil prefix:prefix != nil];
    NSNumber *known = [CHPrefs groupOfChat:key];
    chat.group = group || named || (known ? known.boolValue : [CHPrefs countNamePrefix:key] >= 2);
    [self splitSender:message in:chat];
    if (!hidden) for (NSString *field in @[@"attachmentImage", @"thumbnail", @"thumbnailImage"]) {
        UIImage *image = message.image ? nil : CHGet(content, field);
        if ([image isKindOfClass:UIImage.class] && image.size.width >= 40) message.image = image;
    }
    if (!hidden && !message.image) message.image = CHAttachedPicture(request);
    if (![CHPrefs allowsChat:key group:chat.group] && ![_chats containsObject:chat]) {
        CHLog(@"Bỏ qua tin từ %@ theo bộ lọc, nhóm=%d", app, chat.group);
        return;
    }

    chat.request = request;
    if (!hidden) [self findFaceFor:chat request:request];
    if (!hidden) [self save:message of:chat];
    [self drawGroupFace:chat with:message];
    [self add:message to:chat];
    if (!hidden && !message.image && CHAboutPicture(message.text)) [self fetchPicture:message of:chat request:request];
    CHLog(@"  có dòng phụ=%d, nhóm=%d, có ảnh kèm=%d, có thông báo gốc=%d", group != nil, chat.group, message.image != nil, CHGet(request, @"userNotification") != nil);

    @try { CHDescribe(request, app); } @catch (NSException *exception) { CHLog(@"Mô tả lỗi: %@", exception); }
    NSMutableArray *found = [NSMutableArray array];
    for (id action in CHActions(request)) {
        [found addObject:[NSString stringWithFormat:@"%@(behavior=%ld)", CHString(CHGet(action, @"identifier")) ?: @"?", (long)CHGetInteger(action, @"behavior", -1)]];
    }
    CHLog(@"Tin từ %@, avatar thật=%d, trả lời được=%d, action: %@", app, chat.realAvatar, chat.canReply, [found componentsJoinedByString:@", "]);
}

// "Minh: ok em" thành người gửi Minh, nội dung "ok em". Chỉ tách khi chắc là nhóm.
- (void)splitSender:(CHMessage *)message in:(CHChat *)chat {
    NSString *prefix = chat.group && !message.sender ? CHNamePrefix(message.text) : nil;
    if (!prefix) return;
    message.sender = prefix;
    message.text = [message.text substringFromIndex:[message.text rangeOfString:@": "].location + 2];
}

#pragma mark Tin cũ

static dispatch_queue_t CHHistoryQueue(void) {
    static dispatch_queue_t queue;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ queue = dispatch_queue_create("com.htpn.chathtpn.history", DISPATCH_QUEUE_SERIAL); });
    return queue;
}

static NSCache<NSString *, UIImage *> *CHFaceCache(void) {
    static NSCache *cache;
    if (!cache) {
        cache = [NSCache new];
        cache.countLimit = 80;
    }
    return cache;
}

+ (UIImage *)faceOf:(NSString *)name app:(NSString *)app {
    if (!name) return nil;
    NSString *key = [NSString stringWithFormat:@"%@|%@", app, name];
    UIImage *image = [CHFaceCache() objectForKey:key];
    if (!image) {
        image = CHSavedFace(app, name) ?: CHInitialsAvatar(name);
        [CHFaceCache() setObject:image forKey:key];
    }
    return image;
}

// Nhóm chưa có ảnh riêng: ghép ảnh vài người vừa nhắn, giống cách Zalo và Messenger làm.
- (void)drawGroupFace:(CHChat *)chat with:(CHMessage *)incoming {
    if (!chat.group || chat.realAvatar) return;
    NSMutableOrderedSet<NSString *> *people = [NSMutableOrderedSet orderedSet];
    if (incoming.sender) [people addObject:incoming.sender];
    for (CHMessage *message in chat.messages.reverseObjectEnumerator) {
        if (message.sender && !message.mine) [people addObject:message.sender];
        if (people.count == 4) break;
    }
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(120, 120)];
    NSUInteger hash = chat.title.hash;
    chat.avatar = [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [[UIColor colorWithHue:(hash % 360) / 360.0 saturation:people.count > 1 ? 0.12 : 0.6 brightness:people.count > 1 ? 0.95 : 0.7 alpha:1] setFill];
        [context fillRect:CGRectMake(0, 0, 120, 120)];
        if (people.count < 2) {
            UIImage *icon = [[UIImage systemImageNamed:@"person.3.fill"] imageWithTintColor:UIColor.whiteColor renderingMode:UIImageRenderingModeAlwaysOriginal];
            CGFloat width = 76, height = width * icon.size.height / MAX(icon.size.width, 1);
            [icon drawInRect:CGRectMake((120 - width) / 2, (120 - height) / 2, width, height)];
            return;
        }
        CGPoint two[] = {{41, 48}, {79, 72}}, four[] = {{41, 41}, {79, 41}, {41, 79}, {79, 79}};
        CGPoint *places = people.count == 2 ? two : four;
        CGFloat side = people.count == 2 ? 50 : 38;
        for (NSUInteger i = 0; i < people.count; i++) {
            CGRect box = CGRectMake(places[i].x - side / 2, places[i].y - side / 2, side, side);
            CGContextSaveGState(context.CGContext);
            [[UIBezierPath bezierPathWithOvalInRect:box] addClip];
            [[CHStore faceOf:people[i] app:chat.app] drawInRect:box];
            CGContextRestoreGState(context.CGContext);
        }
    }];
}

- (void)save:(CHMessage *)message of:(CHChat *)chat {
    if (!CHPrefs.savesHistory || [chat.app isEqualToString:kTestApp] || ![CHPrefs allowsChat:chat.key group:chat.group]) return;
    NSMutableDictionary *row = [@{@"x": message.text, @"m": @(message.mine), @"t": @(message.date.timeIntervalSince1970)} mutableCopy];
    if (message.sender) row[@"s"] = message.sender;
    UIImage *image = message.image;
    NSString *imagePath = image ? CHChatFile(chat.app, chat.title, [NSString stringWithFormat:@"-n%.0f.m.jpg", message.date.timeIntervalSince1970 * 1000]) : nil;
    if (imagePath) row[@"p"] = imagePath.lastPathComponent;
    NSString *path = CHChatFile(chat.app, chat.title, @".n.json"), *app = chat.app, *name = chat.title;
    dispatch_async(CHHistoryQueue(), ^{
        if (imagePath) [UIImageJPEGRepresentation(image, 0.8) writeToFile:imagePath atomically:YES];
        NSMutableArray *rows = CHSavedRows(CHReadJSON(path)).mutableCopy;
        [rows addObject:row];
        if (rows.count > CH_MAX_SAVED) [rows removeObjectsInRange:NSMakeRange(0, rows.count - CH_MAX_SAVED)];
        CHWriteJSON(@{@"app": app, @"name": name, @"messages": rows}, path);
    });
}

static NSArray<CHMessage *> *CHLoadRows(NSString *path) {
    NSMutableArray *out = [NSMutableArray array];
    for (NSDictionary *row in CHSavedRows(CHReadJSON(path))) {
        CHMessage *message = [CHMessage new];
        message.text = row[@"x"];
        message.sender = row[@"s"];
        message.mine = [row[@"m"] boolValue];
        NSString *picture = [row[@"p"] lastPathComponent];
        if ([picture hasSuffix:@".m.jpg"]) message.imagePath = [kCHFolder stringByAppendingPathComponent:picture];
        message.seenAt = [row[@"c"] isKindOfClass:NSNumber.class] ? [row[@"c"] doubleValue] : 0;
        if (row[@"t"]) message.date = [NSDate dateWithTimeIntervalSince1970:[row[@"t"] doubleValue]];
        [out addObject:message];
    }
    return out;
}

// Cùng một tin có thể vừa đến bằng thông báo vừa đọc được trong app, giờ lệch nhau một chút.
static BOOL CHAboutPicture(NSString *text) {
    return text.length < 80 && [text rangeOfString:@"^\\[|^📎|ảnh|hình|sticker|nhãn dán|file|tệp|video|photo|image|attachment" options:NSRegularExpressionSearch | NSCaseInsensitiveSearch].location != NSNotFound;
}

static BOOL CHSameMessage(CHMessage *a, CHMessage *b) {
    if (a.mine != b.mine) return NO;
    if (a.imagePath && b.imagePath) return [a.imagePath isEqualToString:b.imagePath];
    if (a.imagePath || b.imagePath) {
        // Thông báo ghi "[Hình ảnh]" hay "đã gửi một ảnh", còn trong app là chính tấm ảnh đó.
        NSString *text = a.imagePath ? b.text : a.text;
        return CHAboutPicture(text) && a.date && b.date && fabs([a.date timeIntervalSinceDate:b.date]) < 120;
    }
    if (![a.text isEqualToString:b.text] && ![a.text hasSuffix:[@": " stringByAppendingString:b.text]] && ![b.text hasSuffix:[@": " stringByAppendingString:a.text]]) return NO;
    return !a.date || !b.date || fabs([a.date timeIntervalSinceDate:b.date]) < 120;
}

static BOOL CHContains(NSArray<CHMessage *> *list, CHMessage *message) {
    for (CHMessage *item in list) if (CHSameMessage(item, message)) {
        if (message.imagePath && !item.imagePath) item.imagePath = message.imagePath;
        return YES;
    }
    return NO;
}

// Messenger không cho biết giờ gửi của từng ảnh. Dòng "Đã gửi ảnh cho bạn" được thay bằng ảnh
// nằm cuối đoạn chat, tính từ dưới lên, và chỉ nhận ảnh thấy được sau khi thông báo đó đến.
static void CHFillPictures(CHChat *chat, NSMutableArray<CHMessage *> *saved) {
    NSInteger at = (NSInteger)chat.messages.count - 1;
    for (NSInteger i = (NSInteger)saved.count - 1; i >= 0; i--) {
        CHMessage *picture = saved[i];
        if (picture.date) return;
        if (picture.mine || !picture.imagePath) continue;
        while (at >= 0) {
            CHMessage *line = chat.messages[at];
            if (!line.mine && line.date && !line.imagePath && !line.image && CHAboutPicture(line.text)) break;
            at--;
        }
        if (at < 0) return;
        CHMessage *line = chat.messages[at--];
        if (picture.seenAt < line.date.timeIntervalSince1970) return;
        line.imagePath = picture.imagePath;
    }
}

- (void)prepareOlder:(CHChat *)chat {
    if (chat.olderLoaded || [chat.app isEqualToString:kTestApp]) return;
    NSMutableArray<CHMessage *> *all = [NSMutableArray array];
    BOOL timed = YES;
    NSMutableArray<CHMessage *> *seen = [CHLoadRows(CHChatFile(chat.app, chat.title, @".a.json")) mutableCopy];
    CHFillPictures(chat, seen);
    for (CHMessage *message in seen) {
        if (!message.date) timed = NO;
        if (!CHContains(chat.messages, message)) [all addObject:message];
    }
    NSArray *fromApp = all.copy;
    for (CHMessage *message in CHLoadRows(CHChatFile(chat.app, chat.title, @".n.json"))) {
        if (!CHContains(chat.messages, message) && !CHContains(fromApp, message)) [all addObject:message];
    }
    if (timed) [all sortWithOptions:NSSortStable usingComparator:^NSComparisonResult(CHMessage *a, CHMessage *b) { return [a.date compare:b.date]; }];
    chat.older = all;
}

- (NSInteger)loadOlder:(CHChat *)chat {
    NSArray *older = chat.older;
    if (older.count == 0) return 0;
    NSMutableArray *all = older.mutableCopy;
    [all addObjectsFromArray:chat.messages];
    BOOL timed = YES;
    for (CHMessage *message in all) if (!message.date) timed = NO;
    // Tin mình trả lời trong app có thể xen giữa các tin đã đến bong bóng.
    if (timed) [all sortWithOptions:NSSortStable usingComparator:^NSComparisonResult(CHMessage *a, CHMessage *b) { return [a.date compare:b.date]; }];
    chat.messages = all;
    chat.older = nil;
    chat.olderLoaded = YES;
    [self drawGroupFace:chat with:nil];
    return older.count;
}

- (void)clearHistory {
    for (CHChat *chat in _chats) chat.older = nil;
    dispatch_async(CHHistoryQueue(), ^{
        NSFileManager *files = NSFileManager.defaultManager;
        int removed = 0;
        for (NSString *name in [files contentsOfDirectoryAtPath:kCHFolder error:nil]) {
            if ([name hasSuffix:@".json"] || [name hasSuffix:@".m.jpg"]) removed += [files removeItemAtPath:[kCHFolder stringByAppendingPathComponent:name] error:nil];
        }
        CHLog(@"Đã xoá %d file tin nhắn", removed);
    });
    [self changed:nil];
}

- (void)readMeta {
    static BOOL scheduled;
    if (scheduled) return;
    scheduled = YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), CHHistoryQueue(), ^{
        dispatch_async(dispatch_get_main_queue(), ^{ scheduled = NO; });
        NSMutableArray<NSDictionary *> *found = [NSMutableArray array];
        for (NSString *file in [NSFileManager.defaultManager contentsOfDirectoryAtPath:kCHFolder error:nil]) {
            if (![file hasSuffix:@".a.json"]) continue;
            NSString *path = [kCHFolder stringByAppendingPathComponent:file];
            NSDate *date = [NSFileManager.defaultManager attributesOfItemAtPath:path error:nil].fileModificationDate;
            if (!date || -date.timeIntervalSinceNow > 600) continue;
            NSDictionary *root = CHReadJSON(path);
            if (CHString(root[@"app"]) && CHString(root[@"name"])) [found addObject:root];
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            for (NSDictionary *root in found) {
                NSNumber *group = [root[@"group"] isKindOfClass:NSNumber.class] ? root[@"group"] : nil;
                NSString *key = [NSString stringWithFormat:@"%@|%@", root[@"app"], CHCleanName(root[@"name"])];
                if (!group && ([CHPrefs groupOfChat:key] || [CHPrefs countNamePrefix:key] > 0)) continue;
                [CHPrefs rememberChat:key app:root[@"app"] name:CHCleanName(root[@"name"]) group:group prefix:NO];
                for (CHChat *chat in self->_chats) if (group && [chat.key isEqualToString:key]) chat.group = group.boolValue;
            }
        });
    });
}

- (void)fetchPicture:(CHMessage *)message of:(CHChat *)chat request:(id)request {
    NSURL *url = CHPictureLink(CHUserInfo(request));
    CHLog(@"  tin có ảnh, link trong thông báo=%d", url != nil);
    if (!url) return;
    [[NSURLSession.sharedSession dataTaskWithURL:url completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        BOOL ok = [response isKindOfClass:NSHTTPURLResponse.class] && ((NSHTTPURLResponse *)response).statusCode == 200 && data.length < 12 * 1024 * 1024;
        UIImage *image = ok ? [UIImage imageWithData:data] : nil;
        CHLog(@"  tải ảnh trong tin: %d", image != nil);
        if (!image) return;
        dispatch_async(dispatch_get_main_queue(), ^{
            message.image = image;
            [self changed:nil];
        });
    }] resume];
}

- (void)findFaceFor:(CHChat *)chat request:(id)request {
    if (chat.realAvatar) return;
    NSString *source = @"thông báo";
    UIImage *photo = CHSenderAvatar(request);
    if (!photo) {
        photo = CHSavedFace(chat.app, chat.title);
        source = @"ảnh đã lưu";
    }
    if (photo) {
        chat.avatar = photo;
        chat.realAvatar = YES;
        CHLog(@"Ảnh đại diện %@ lấy từ %@", chat.app, source);
        return;
    }
    // Nhóm: link trong thông báo có thể là ảnh người gửi chứ không phải ảnh nhóm.
    NSURL *url = CHString(CHGet(CHGet(request, @"content"), @"subtitle")) ? nil : CHFaceLink(CHUserInfo(request));
    if (!url) return;
    [[NSURLSession.sharedSession dataTaskWithURL:url completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        BOOL ok = [response isKindOfClass:NSHTTPURLResponse.class] && ((NSHTTPURLResponse *)response).statusCode == 200 && data.length < 4 * 1024 * 1024;
        UIImage *image = ok ? [UIImage imageWithData:data] : nil;
        CHLog(@"Tải ảnh %@ từ link trong thông báo: %d", chat.app, image != nil);
        if (!image) return;
        dispatch_async(dispatch_get_main_queue(), ^{
            if (chat.realAvatar) return;
            chat.avatar = image;
            chat.realAvatar = YES;
            [self changed:nil];
        });
    }] resume];
}

- (void)reloadFaces {
    // Nhiều ảnh thường về cùng lúc, gộp lại vẽ một lần.
    static BOOL scheduled;
    if (scheduled) return;
    scheduled = YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 2), dispatch_get_main_queue(), ^{
        scheduled = NO;
        BOOL found = NO;
        [CHFaceCache() removeAllObjects];
        for (CHChat *chat in self->_chats) {
            UIImage *photo = CHSavedFace(chat.app, chat.title);
            if (!photo) {
                [self drawGroupFace:chat with:nil];
                continue;
            }
            chat.avatar = photo;
            chat.realAvatar = found = YES;
        }
        if (found) [self changed:nil];
    });
}

- (void)add:(CHMessage *)message to:(CHChat *)chat {
    [chat.messages addObject:message];
    if (chat.messages.count > kMaxMessages) [chat.messages removeObjectAtIndex:0];
    if (!message.mine) chat.unread++;
    [_chats removeObject:chat];
    [_chats insertObject:chat atIndex:0];
    if (_chats.count > kMaxChats) [_chats removeLastObject];
    [self changed:message.mine ? nil : chat];
}

- (void)modify:(id)request {
    NSString *identifier = CHString(CHGet(request, @"notificationIdentifier"));
    if (!identifier) return;
    for (CHChat *chat in _chats) for (CHMessage *message in chat.messages) {
        if (![message.identifier isEqualToString:identifier]) continue;
        message.text = [self textOf:request];
        if (![CHString(CHGet(CHGet(request, @"content"), @"subtitle")) length]) message.sender = nil;
        [self splitSender:message in:chat];
        if (message == chat.messages.lastObject) chat.request = request;
        [self changed:nil];
        return;
    }
}

// App tự rút thông báo, thường vì bạn đã đọc trong app hoặc ở máy khác.
- (void)withdraw:(id)request {
    NSString *identifier = CHString(CHGet(request, @"notificationIdentifier"));
    if (!identifier) return;
    for (CHChat *chat in _chats) for (CHMessage *message in chat.messages) {
        if (![message.identifier isEqualToString:identifier]) continue;
        if (chat.unread > 0) {
            chat.unread--;
            [self changed:nil];
        }
        return;
    }
}

- (void)markRead:(CHChat *)chat {
    if (chat.unread == 0) return;
    chat.unread = 0;
    [self changed:nil];
}

- (void)removeChat:(CHChat *)chat {
    [_chats removeObject:chat];
    [self changed:nil];
}

- (void)removeAll {
    [_chats removeAllObjects];
    [self changed:nil];
}

- (void)dropDisallowed {
    for (CHChat *chat in _chats.copy) {
        if (!CHPrefs.enabled || !([CHPrefs allowsApp:chat.app] || [chat.app isEqualToString:kTestApp])) [_chats removeObject:chat];
        else if (![chat.app isEqualToString:kTestApp] && ![CHPrefs allowsChat:chat.key group:chat.group]) [_chats removeObject:chat];
    }
    [self changed:nil];
}

- (void)addTestChat {
    CHChat *chat = nil;
    for (CHChat *item in _chats) if ([item.app isEqualToString:kTestApp]) chat = item;
    if (!chat) {
        chat = [CHChat new];
        chat.app = kTestApp;
        chat.key = kTestApp;
        chat.title = @"Chat HTPN";
        chat.avatar = CHInitialsAvatar(chat.title);
    }
    CHMessage *message = [CHMessage new];
    message.text = @"Tin nhắn thử. Kéo bong bóng để di chuyển, chạm để mở.";
    message.date = [NSDate date];
    [self add:message to:chat];
}

#pragma mark Trả lời và mở

- (void)reply:(NSString *)text to:(CHChat *)chat completion:(void (^)(BOOL))completion {
    __block BOOL finished = NO;
    void (^finish)(BOOL) = ^(BOOL accepted) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (finished) return;
            finished = YES;
            if (accepted) {
                CHMessage *message = [CHMessage new];
                message.text = text;
                message.date = [NSDate date];
                message.mine = YES;
                [self save:message of:chat];
                [self add:message to:chat];
            }
            completion(accepted);
        });
    };
    if ([chat.app isEqualToString:kTestApp]) {
        finish(YES);
        return;
    }
    NSString *app = chat.app;
    id request = chat.request;
    void (^throughSystem)(void (^)(void)) = ^(void (^refused)(void)) {
        id action = CHReplyAction(request);
        NSDictionary *parameters = @{@"UIUserNotificationActionResponseTypedTextKey": text};
        __block BOOL answered = NO;
        BOOL started = action && CHRun(action, parameters, ^(BOOL success) {
            dispatch_async(dispatch_get_main_queue(), ^{
                if (answered) return;
                answered = YES;
                CHLog(@"Trả lời %@ qua iOS: %d", app, success);
                if (success) finish(YES);
                else refused();
            });
        });
        if (!started) {
            refused();
            return;
        }
        // Im lặng thì không biết đã gửi hay chưa, nên không thử cách khác để tránh gửi hai lần.
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 8 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
            if (answered) return;
            answered = YES;
            CHLog(@"Trả lời %@ qua iOS: quá 8 giây không có phản hồi", app);
            finish(NO);
        });
    };
    // App đang mở thường đã rút thông báo nên iOS từ chối: đưa thẳng cho app trước.
    if ([CHFrontmostApp() isEqualToString:app]) {
        [self ask:text request:request app:app wake:NO done:^(BOOL ok) {
            if (ok) finish(YES);
            else throughSystem(^{ finish(NO); });
        }];
    } else {
        throughSystem(^{ [self ask:text request:request app:app wake:YES done:finish]; });
    }
}

// Nhờ phần chạy trong Zalo/Messenger đưa câu trả lời cho app.
- (void)ask:(NSString *)text request:(id)request app:(NSString *)app wake:(BOOL)wake done:(void (^)(BOOL))done {
    id notification = CHGet(request, @"userNotification");
    NSString *action = CHString(CHGet(CHReplyAction(request), @"identifier"));
    NSError *error = nil;
    NSData *archive = [notification isKindOfClass:UNNotification.class] ? [NSKeyedArchiver archivedDataWithRootObject:notification requiringSecureCoding:YES error:&error] : nil;
    if (!archive || !action || _askDone) {
        CHLog(@"Không đưa thẳng cho %@ được: thông báo=%d, action=%@, lỗi=%@", app, notification != nil, action, error);
        done(NO);
        return;
    }
    NSString *identifier = NSUUID.UUID.UUIDString, *path = [kCHFolder stringByAppendingPathComponent:@"tra-loi.json"];
    CHWriteJSON(@{@"id": identifier, @"app": app, @"action": action, @"text": text, @"note": [archive base64EncodedStringWithOptions:0],
                  @"t": @(NSDate.date.timeIntervalSince1970)}, path);
    _askID = identifier;
    _askDone = [done copy];
    if (wake) CHWakeApp(app);
    // App vừa được đánh thức cần thời gian để sẵn sàng nên gọi lại vài lần. App chỉ xử lý mỗi mã một lần.
    double times[] = {0, 1, 2.5, 4.5, 7};
    for (int i = 0; i < (wake ? 5 : 2); i++) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(times[i] * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if ([self->_askID isEqualToString:identifier]) notify_post(CH_REPLY_ASK);
        });
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (wake ? 9 : 3) * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        if (![self->_askID isEqualToString:identifier]) return;
        CHLog(@"%@ không nhận câu trả lời", app);
        [self finishAsk:NO];
    });
}

- (void)finishAsk:(BOOL)ok {
    void (^done)(BOOL) = _askDone;
    _askID = nil;
    _askDone = nil;
    for (NSString *name in @[@"tra-loi.json", @"tra-loi-xong.json"]) [NSFileManager.defaultManager removeItemAtPath:[kCHFolder stringByAppendingPathComponent:name] error:nil];
    if (done) done(ok);
}

- (void)replyAnswered {
    NSDictionary *answer = CHReadJSON([kCHFolder stringByAppendingPathComponent:@"tra-loi-xong.json"]);
    if (!_askID || ![answer[@"id"] isEqual:_askID]) return;
    BOOL ok = [answer[@"ok"] isKindOfClass:NSNumber.class] && [answer[@"ok"] boolValue];
    CHLog(@"Đưa thẳng cho app: %d %@", ok, CHString(answer[@"why"]) ?: @"");
    [self finishAsk:ok];
}

// Chạy hành động mặc định của thông báo để vào đúng cuộc trò chuyện. Không được thì mở app.
- (void)open:(CHChat *)chat {
    if ([chat.app isEqualToString:kTestApp]) return;
    NSString *app = chat.app;
    id action = CHGet(chat.request, @"defaultAction");
    BOOL started = action && CHRun(action, @{}, ^(BOOL success) { CHLog(@"Mở chat %@: %d", app, success); });
    if (!started) {
        CHOpenApp(app);
        return;
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (!CHDeviceLocked() && ![CHFrontmostApp() isEqualToString:app]) CHOpenApp(app);
    });
}

@end
