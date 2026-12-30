#import "CHStore.h"
#import "CHUtil.h"
#import "CHFaceFile.h"
#import <objc/message.h>
#import <objc/runtime.h>

static NSString *const kTestApp = @"com.htpn.chathtpn.test";
static const NSUInteger kMaxChats = 8, kMaxMessages = 50;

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
static NSURL *CHFaceLink(id value, NSString *key, int depth) {
    if (depth > 6) return nil;
    if ([value isKindOfClass:NSDictionary.class]) {
        for (id name in value) {
            NSURL *url = CHFaceLink([value objectForKey:name], [name description], depth + 1);
            if (url) return url;
        }
    } else if ([value isKindOfClass:NSArray.class]) {
        for (id item in value) {
            NSURL *url = CHFaceLink(item, key, depth + 1);
            if (url) return url;
        }
    } else if ([value isKindOfClass:NSString.class] && [value length] < 20000) {
        if ([value hasPrefix:@"{"] || [value hasPrefix:@"["]) {
            id inner = [NSJSONSerialization JSONObjectWithData:[value dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
            return inner ? CHFaceLink(inner, key, depth + 1) : nil;
        }
        if (![value hasPrefix:@"https://"]) return nil;
        NSURL *url = [NSURL URLWithString:value];
        if (!url.host || !CHTrustedHost(url.host.lowercaseString)) return nil;
        NSString *hint = [NSString stringWithFormat:@"%@ %@", key, url.host].lowercaseString;
        for (NSString *word in @[@"ava", @"profile", @"sender", @"pic", @"icon"]) if ([hint containsString:word]) return url;
    }
    return nil;
}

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

#pragma mark - Kho

@implementation CHStore {
    NSMutableArray<CHChat *> *_chats;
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
    NSString *name = group ?: title;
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
    chat.request = request;
    if (!hidden) [self findFaceFor:chat request:request];
    CHMessage *message = [CHMessage new];
    message.identifier = identifier;
    message.sender = group ? title : nil;
    message.text = [self textOf:request];
    message.date = date;
    [self add:message to:chat];

    @try { CHDescribe(request, app); } @catch (NSException *exception) { CHLog(@"Mô tả lỗi: %@", exception); }
    NSMutableArray *found = [NSMutableArray array];
    for (id action in CHActions(request)) {
        [found addObject:[NSString stringWithFormat:@"%@(behavior=%ld)", CHString(CHGet(action, @"identifier")) ?: @"?", (long)CHGetInteger(action, @"behavior", -1)]];
    }
    CHLog(@"Tin từ %@, avatar thật=%d, trả lời được=%d, action: %@", app, chat.realAvatar, chat.canReply, [found componentsJoinedByString:@", "]);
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
    NSURL *url = CHString(CHGet(CHGet(request, @"content"), @"subtitle")) ? nil : CHFaceLink(CHUserInfo(request), @"", 0);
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
    BOOL found = NO;
    for (CHChat *chat in _chats) {
        if (chat.realAvatar) continue;
        UIImage *photo = CHSavedFace(chat.app, chat.title);
        if (!photo) continue;
        chat.avatar = photo;
        chat.realAvatar = found = YES;
    }
    if (found) [self changed:nil];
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
                [self add:message to:chat];
            }
            completion(accepted);
        });
    };
    if ([chat.app isEqualToString:kTestApp]) {
        finish(YES);
        return;
    }
    id action = CHReplyAction(chat.request);
    NSDictionary *parameters = @{@"UIUserNotificationActionResponseTypedTextKey": text};
    BOOL started = action && CHRun(action, parameters, ^(BOOL success) {
        CHLog(@"Trả lời %@: iOS báo %d", chat.app, success);
        finish(success);
    });
    if (!started) finish(NO);
    else dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 8 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        if (!finished) CHLog(@"Trả lời %@: quá 8 giây không có phản hồi", chat.app);
        finish(NO);
    });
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
