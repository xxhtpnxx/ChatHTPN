#import "CHStore.h"
#import "CHUtil.h"
#import <objc/message.h>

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

static UIImage *CHSenderAvatar(id request) {
    id content = CHGet(request, @"content");
    NSMutableArray *contexts = [NSMutableArray array];
    for (id owner in @[content ?: NSNull.null, CHGet(request, @"bulletin") ?: NSNull.null, CHGet(request, @"userNotification") ?: NSNull.null]) {
        id context = CHGet(owner, @"communicationContext");
        if (context) [contexts addObject:context];
    }
    for (id context in contexts) {
        for (id owner in @[context, CHGet(context, @"sender") ?: NSNull.null]) {
            for (NSString *name in @[@"contentURL", @"imageURL"]) {
                NSURL *url = CHGet(owner, name);
                if (![url isKindOfClass:NSURL.class] || !url.isFileURL) continue;
                UIImage *image = [UIImage imageWithContentsOfFile:url.path];
                if (image) return image;
            }
        }
    }
    return nil;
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
    if (!chat.realAvatar) {
        UIImage *photo = CHSenderAvatar(request);
        if (photo) {
            chat.avatar = photo;
            chat.realAvatar = YES;
        }
    }
    CHMessage *message = [CHMessage new];
    message.identifier = identifier;
    message.sender = group ? title : nil;
    message.text = [self textOf:request];
    message.date = date;
    [self add:message to:chat];

    NSMutableArray *found = [NSMutableArray array];
    for (id action in CHActions(request)) {
        [found addObject:[NSString stringWithFormat:@"%@(behavior=%ld)", CHString(CHGet(action, @"identifier")) ?: @"?", (long)CHGetInteger(action, @"behavior", -1)]];
    }
    CHLog(@"Tin từ %@, avatar thật=%d, trả lời được=%d, action: %@", app, chat.realAvatar, chat.canReply, [found componentsJoinedByString:@", "]);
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
