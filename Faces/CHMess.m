// Đọc tên và ảnh của chat đang mở trong Messenger. Phần dò màn hình lấy từ MessHTPN (HTThread.m).
#import "CHFaces.h"
#import "CHHistory.h"
#import <objc/runtime.h>

static BOOL HTMatch(NSString *s, NSString *pattern) {
    return [s rangeOfString:pattern options:NSRegularExpressionSearch | NSCaseInsensitiveSearch].location != NSNotFound;
}

static BOOL HTIsModel(id obj) {
    Class model = NSClassFromString(@"MSGModel");
    return model && [obj isKindOfClass:model];
}

/// Gọi getter không tham số của một MSGModel. Số nguyên trả về dạng NSNumber.
static id HTGet(id model, NSString *name) {
    SEL sel = NSSelectorFromString(name);
    @try {
        if (![model respondsToSelector:sel]) return nil;
        NSMethodSignature *sig = [model methodSignatureForSelector:sel];
        if (!sig || sig.numberOfArguments != 2) return nil;
        char type = sig.methodReturnType[0];
        if (type != '@' && type != 'q' && type != 'Q') return nil;
        NSInvocation *inv = [NSInvocation invocationWithMethodSignature:sig];
        inv.selector = sel;
        [inv invokeWithTarget:model];
        if (type == '@') {
            __unsafe_unretained id value = nil;
            [inv getReturnValue:&value];
            return value;
        }
        long long number = 0;
        [inv getReturnValue:&number];
        return @(number);
    } @catch (NSException *e) {
        return nil;
    }
}

/// Các ivar kiểu đối tượng, từ lớp của obj lên tới lớp hệ thống.
static void HTEachObjectIvar(id obj, void (^block)(NSString *name, NSString *type, Ivar ivar)) {
    for (Class c = object_getClass(obj); c && c != UIViewController.class && c != NSObject.class; c = class_getSuperclass(c)) {
        unsigned count = 0;
        Ivar *list = class_copyIvarList(c, &count);
        for (unsigned i = 0; i < count; i++) {
            const char *name = ivar_getName(list[i]), *type = ivar_getTypeEncoding(list[i]);
            if (name && type && type[0] == '@' && type[1] != '?') block(@(name), @(type), list[i]);
        }
        free(list);
    }
}

#pragma mark - Tên đoạn chat

NSString *HTCleanTitle(NSString *s) {
    s = [s stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!s.length || s.length > 100 || HTMatch(s, @"^[0-9+ ]{1,4}$")) return nil;
    if (HTMatch(s, @"^(back|quay lại|trở lại|messenger|chats?|đoạn chat)$")) return nil;
    return s;
}

void HTCollectText(UIView *view, UIWindow *window, CGFloat bottom, NSMutableArray *out, int *budget) {
    if (view.hidden || view.alpha < 0.05 || --*budget < 0) return;
    CGRect r = [view convertRect:view.bounds toView:window];
    if (CGRectGetMinY(r) > bottom) return;
    // Không lấy chữ trong danh sách tin nhắn chạy phía dưới thanh tiêu đề.
    if ([view isKindOfClass:UIScrollView.class]) return;
    NSString *text = nil;
    if ([view isKindOfClass:UILabel.class]) text = ((UILabel *)view).text;
    else if (!view.subviews.count && ![view isKindOfClass:UIControl.class]) text = view.accessibilityLabel;
    text = HTCleanTitle(text ?: @"");
    if (text && CGRectGetMaxY(r) <= bottom + 4 && CGRectGetWidth(r) > 0 && CGRectGetMinX(r) >= 0)
        [out addObject:@[text, @(CGRectGetMinY(r)), @(CGRectGetMinX(r)), @(fabs(r.size.width - r.size.height) < 2)]];
    for (UIView *sub in view.subviews) HTCollectText(sub, window, bottom, out, budget);
}

static NSString *HTTitleFrom(UIViewController *vc) {
    __block NSString *found = nil;
    HTEachObjectIvar(vc, ^(NSString *name, NSString *type, Ivar iv) {
        if (found || !HTMatch(name, @"navigationData")) return;
        id data = object_getIvar(vc, iv);
        if (!HTIsModel(data)) return;
        for (NSString *n in @[@"threadName", @"threadTitle", @"displayName", @"title", @"name"]) {
            id v = HTGet(data, n);
            if ([v isKindOfClass:NSString.class] && (found = HTCleanTitle(v))) return;
        }
    });
    if (found) return found;
    if ((found = HTCleanTitle(vc.navigationItem.title ?: @""))) return found;

    // Chữ nằm cao nhất trên thanh tiêu đề là tên; dòng dưới thường là "Đang hoạt động".
    UIWindow *w = vc.view.window;
    NSMutableArray *texts = [NSMutableArray array];
    int budget = 1500;
    HTCollectText(vc.navigationController.view ?: vc.view, w, w.safeAreaInsets.top + 56, texts, &budget);
    [texts sortUsingComparator:^NSComparisonResult(NSArray *a, NSArray *b) {
        double dy = [a[1] doubleValue] - [b[1] doubleValue];
        if (fabs(dy) > 3) return dy < 0 ? NSOrderedAscending : NSOrderedDescending;
        return [a[2] compare:b[2]];
    }];
    return texts.firstObject[0] ?: @"";
}

#pragma mark - Ảnh đại diện

static void HTCollectSquares(UIView *view, UIWindow *window, CGFloat bottom, NSMutableArray<UIView *> *out, int *budget) {
    if (view.hidden || view.alpha < 0.05 || --*budget < 0 || [view isKindOfClass:UIScrollView.class]) return;
    CGRect r = [view convertRect:view.bounds toView:window];
    if (CGRectGetMinY(r) > bottom) return;
    CGFloat w = CGRectGetWidth(r), h = CGRectGetHeight(r);
    if (w >= 24 && w <= 64 && fabs(w - h) < 2 && CGRectGetMinX(r) >= 0 && CGRectGetMaxY(r) <= bottom + 4 && ![view isKindOfClass:UILabel.class])
        [out addObject:view];
    for (UIView *sub in view.subviews) HTCollectSquares(sub, window, bottom, out, budget);
}

/// Ảnh thật có nhiều mức sáng; icon, khung chờ tải hoặc vùng trống thì gần như một màu.
BOOL HTLooksLikePhoto(UIImage *image) {
    enum { N = 16 };
    unsigned char px[N * N] = {0};
    CGColorSpaceRef gray = CGColorSpaceCreateDeviceGray();
    CGContextRef ctx = CGBitmapContextCreate(px, N, N, 8, N, gray, (CGBitmapInfo)kCGImageAlphaNone);
    CGColorSpaceRelease(gray);
    if (!ctx || !image) { CGContextRelease(ctx); return NO; }
    UIGraphicsPushContext(ctx);
    [image drawInRect:CGRectMake(0, 0, N, N)];
    UIGraphicsPopContext();
    CGContextRelease(ctx);
    int levels[16] = {0}, used = 0;
    for (int y = 4; y < 12; y++) for (int x = 4; x < 12; x++) levels[px[y * N + x] / 16]++; // chỉ xét giữa ảnh, tránh viền tròn
    for (int i = 0; i < 16; i++) used += levels[i] > 0;
    return used >= 3;
}

/// Ảnh gốc trong UIImageView hoặc layer, bỏ qua icon một màu. Lấy ảnh gốc thì không dính chấm xanh đang hoạt động.
UIImage *HTPhotoInside(UIView *view, int depth) {
    if (depth > 6 || view.hidden) return nil;
    if ([view isKindOfClass:UIImageView.class]) {
        UIImage *i = ((UIImageView *)view).image;
        if (i && !i.isSymbolImage && i.renderingMode != UIImageRenderingModeAlwaysTemplate && i.size.width * i.scale >= 48) return i;
    }
    id contents = view.layer.contents;
    CGFloat w = view.bounds.size.width, h = view.bounds.size.height;
    if (contents && w >= 24 && fabs(w - h) < 2 && CFGetTypeID((__bridge CFTypeRef)contents) == CGImageGetTypeID()) {
        UIImage *i = [UIImage imageWithCGImage:(__bridge CGImageRef)contents];
        if (i.size.width >= 48 && HTLooksLikePhoto(i)) return i;
    }
    for (UIView *sub in view.subviews) {
        UIImage *i = HTPhotoInside(sub, depth + 1);
        if (i) return i;
    }
    return nil;
}

UIImage *HTWithoutDot(UIImage *image, BOOL pair) {
    enum { N = 96, FROM = 59 };
    if (!image || image.size.width <= 0 || fabs(image.size.width / image.size.height - 1) > 0.05) return image;
    static unsigned char px[N * N * 4]; // chỉ gọi trên main thread
    memset(px, 0, sizeof px);
    CGColorSpaceRef rgb = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef ctx = CGBitmapContextCreate(px, N, N, 8, N * 4, rgb, (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(rgb);
    if (!ctx) return image;
    CGContextTranslateCTM(ctx, 0, N);
    CGContextScaleCTM(ctx, 1, -1);
    UIGraphicsPushContext(ctx);
    [image drawInRect:CGRectMake(0, 0, N, N)];
    UIGraphicsPopContext();
    CGContextRelease(ctx);
    // Đếm điểm đúng màu xanh của Messenger (49,162,76) ở góc dưới bên phải. Đo trên ảnh thật: có chấm khoảng 190, không có thì 0.
    int hits = 0;
    for (int y = FROM; y < N; y++)
        for (int x = FROM; x < N; x++) {
            const unsigned char *p = px + (y * N + x) * 4;
            hits += abs(p[0] - 49) <= 34 && abs(p[1] - 162) <= 34 && abs(p[2] - 76) <= 40;
        }
    if (hits < 60) return image;
    CGSize s = image.size;
    CGRect all = CGRectMake(0, 0, s.width, s.height);
    CGFloat c = 0.87 * s.width, r = 0.235 * s.width;
    UIGraphicsImageRendererFormat *f = [UIGraphicsImageRendererFormat preferredFormat];
    f.scale = image.scale;
    return [[[UIGraphicsImageRenderer alloc] initWithSize:s format:f] imageWithActions:^(UIGraphicsImageRendererContext *g) {
        [image drawInRect:all];
        [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(c - r, c - r, 2 * r, 2 * r)] addClip];
        if (pair) { // giữa hai ảnh ghép là khoảng trắng
            [UIColor.whiteColor setFill];
            UIRectFill(all);
            return;
        }
        // Lấp bằng góc dưới bên trái lật ngang.
        CGContextTranslateCTM(g.CGContext, s.width, 0);
        CGContextScaleCTM(g.CGContext, -1, 1);
        [image drawInRect:all];
    }];
}

static UIImage *HTAvatarFrom(UIViewController *vc) {
    UIWindow *w = vc.view.window;
    UIView *root = vc.navigationController.view ?: vc.view;
    CGFloat bottom = w.safeAreaInsets.top + 56;
    NSMutableArray<UIView *> *squares = [NSMutableArray array];
    int budget = 1500;
    HTCollectSquares(root, w, bottom, squares, &budget);

    // Ảnh đại diện nằm sát bên trái tên. Không thấy tên thì chỉ xét nửa trái thanh tiêu đề.
    CGFloat limit = w.bounds.size.width / 2;
    NSMutableArray *texts = [NSMutableArray array];
    budget = 1500;
    HTCollectText(root, w, bottom, texts, &budget);
    // Ô vuông có nhãn trợ năng chính là ảnh đại diện chứ không phải chữ.
    for (NSArray *t in texts) if ([t[2] doubleValue] > 40 && ![t[3] boolValue]) limit = MIN(limit, [t[2] doubleValue] + 4);
    NSMutableArray<UIView *> *left = [NSMutableArray array];
    for (UIView *v in squares)
        if (CGRectGetMaxX([v convertRect:v.bounds toView:w]) <= limit) [left addObject:v];
    [left sortUsingComparator:^NSComparisonResult(UIView *a, UIView *b) {
        CGRect ra = [a convertRect:a.bounds toView:w], rb = [b convertRect:b.bounds toView:w];
        CGFloat d = CGRectGetMaxX(rb) - CGRectGetMaxX(ra);
        if (fabs(d) > 8) return d > 0 ? NSOrderedDescending : NSOrderedAscending; // gần tên nhất trước
        return [@(CGRectGetWidth(rb)) compare:@(CGRectGetWidth(ra))];              // rồi tới to nhất (nhóm: cả cụm ảnh)
    }];
    for (UIView *v in left) {
        UIImage *image = HTPhotoInside(v, 0);
        if (!image) {
            UIView *target = v;
            for (UIView *s in left)
                if (s != v && [s isDescendantOfView:target] && s.bounds.size.width >= v.bounds.size.width * 0.8) target = s;
            UIGraphicsImageRendererFormat *f = [UIGraphicsImageRendererFormat preferredFormat];
            f.scale = 3;
            image = [[[UIGraphicsImageRenderer alloc] initWithSize:target.bounds.size format:f] imageWithActions:^(UIGraphicsImageRendererContext *c) {
                [target drawViewHierarchyInRect:target.bounds afterScreenUpdates:NO];
            }];
        }
        if (HTLooksLikePhoto(image)) return image;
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
    Class known = NSClassFromString(@"MSGThreadViewController");
    for (UIViewController *vc in HTVisibleControllers(scene).reverseObjectEnumerator)
        if ((known && [vc isKindOfClass:known]) || HTMatch(NSStringFromClass(vc.class), @"ThreadView(Container)?Controller$")) return vc;
    return nil;
}

#pragma mark -

UIViewController *CHMessController(UIWindowScene *scene) { return HTChatController(scene); }

BOOL CHMessChat(UIWindowScene *scene, NSString **name, UIImage *(^*photo)(void)) {
    UIViewController *vc = HTChatController(scene);
    if (!vc) return NO;
    *name = HTTitleFrom(vc);
    *photo = ^{ return HTWithoutDot(HTAvatarFrom(vc), NO); };
    return YES;
}
