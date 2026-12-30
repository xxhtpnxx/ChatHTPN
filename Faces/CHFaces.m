// Chạy trong Zalo và Messenger: thấy chat nào thì lưu ảnh đại diện chat đó cho bong bóng dùng.
// Nếu được phép thì lưu cả các tin đang hiện, để xem lại trong bong bóng.
// Không hook gì trong app, chỉ nhìn màn hình khi app đang mở.
#import "CHFaces.h"
#import "CHHistory.h"
#import "../CHFaceFile.h"
#import <notify.h>

static NSString *sApp;
static BOOL sZalo;
static NSMutableSet<NSString *> *sDone;         // đã lưu trong lần mở app này
static NSMutableSet<NSString *> *sLoading;
static NSString *sLastName;
static int sTries;

static dispatch_queue_t CHQueue(void) {
    static dispatch_queue_t queue;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ queue = dispatch_queue_create("com.htpn.chathtpn.faces", DISPATCH_QUEUE_SERIAL); });
    return queue;
}

static UIImage *CHSmall(UIImage *image) {
    CGFloat side = 180, scale = MAX(side / image.size.width, side / image.size.height);
    CGSize size = CGSizeMake(image.size.width * scale, image.size.height * scale);
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
    format.scale = 1;
    format.opaque = YES;
    return [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(side, side) format:format] imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [UIColor.whiteColor setFill];
        UIRectFill(CGRectMake(0, 0, side, side));
        [image drawInRect:CGRectMake((side - size.width) / 2, (side - size.height) / 2, size.width, size.height)];
    }];
}

static void CHSave(UIImage *image, NSString *name) {
    if (!image || image.size.width < 1 || image.size.height < 1) return;
    NSString *path = CHFacePath(sApp, name);
    [sDone addObject:path];
    UIImage *small = CHSmall(image);
    dispatch_async(CHQueue(), ^{
        // Thư mục do phần bong bóng tạo. Chưa có nghĩa là tweak đang tắt.
        if (![NSFileManager.defaultManager fileExistsAtPath:kCHFolder]) return;
        NSData *data = UIImageJPEGRepresentation(small, 0.85);
        if ([data writeToFile:path options:NSDataWritingAtomic | NSDataWritingFileProtectionCompleteUntilFirstUserAuthentication error:nil]) {
            notify_post(CH_FACE_NOTE);
        }
    });
}

static void CHDownload(NSString *link, NSString *name) {
    NSURL *url = [NSURL URLWithString:link];
    if (!url.host.length || [sLoading containsObject:link]) return;
    [sLoading addObject:link];
    [[NSURLSession.sharedSession dataTaskWithURL:url completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        BOOL ok = [response isKindOfClass:NSHTTPURLResponse.class] && ((NSHTTPURLResponse *)response).statusCode == 200 && data.length < 8 * 1024 * 1024;
        UIImage *image = ok ? [UIImage imageWithData:data] : nil;
        dispatch_async(dispatch_get_main_queue(), ^{
            if (image) CHSave(image, name);
            // Lỗi mạng thì 30 giây sau mới thử lại.
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 30 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ [sLoading removeObject:link]; });
        });
    }] resume];
}

#pragma mark - Danh sách chat

static void CHFindLists(UIView *view, NSMutableArray<UIView *> *out, int *budget) {
    if (view.hidden || view.alpha < 0.05 || --*budget < 0) return;
    if (([view isKindOfClass:UITableView.class] || [view isKindOfClass:UICollectionView.class]) && view.bounds.size.height > 300) [out addObject:view];
    for (UIView *sub in view.subviews) CHFindLists(sub, out, budget);
}

static UIView *CHFindFace(UIView *view, UIView *cell, int depth) {
    if (depth > 10 || view.hidden) return nil;
    CGRect r = [view convertRect:view.bounds toView:cell];
    CGFloat w = r.size.width, h = r.size.height;
    if (view != cell && w >= 40 && w <= 72 && fabs(w - h) < 2 && r.origin.x >= 0 && r.origin.x < 40 && ![view isKindOfClass:UILabel.class]) return view;
    for (UIView *sub in view.subviews) {
        UIView *found = CHFindFace(sub, cell, depth + 1);
        if (found) return found;
    }
    return nil;
}

// Ảnh nhóm chưa đặt ảnh riêng thường ghép từ nhiều ảnh nhỏ.
static int CHSmallPhotos(UIView *view, CGFloat whole, int depth) {
    if (depth > 6 || view.hidden) return 0;
    CGFloat w = view.bounds.size.width, h = view.bounds.size.height;
    if (w >= 12 && w < whole * 0.75 && fabs(w - h) < 3) {
        if ([view isKindOfClass:UIImageView.class] && ((UIImageView *)view).image) return 1;
        if (view.layer.contents && ![view isKindOfClass:UILabel.class]) return 1;
    }
    int count = 0;
    for (UIView *sub in view.subviews) count += CHSmallPhotos(sub, whole, depth + 1);
    return count;
}

static UIImage *CHPicture(UIView *view) {
    if (view.bounds.size.width < 1) return nil;
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
    format.scale = 3;
    return [[[UIGraphicsImageRenderer alloc] initWithSize:view.bounds.size format:format] imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [view drawViewHierarchyInRect:view.bounds afterScreenUpdates:NO];
    }];
}

// Danh sách của Messenger vẽ dính số phút hoạt động vào góc dưới ảnh. Cắt lấy phần trên, bỏ góc đó.
static UIImage *CHWithoutTime(UIImage *image) {
    uint8_t pixel[4] = {0};
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(pixel, 1, 1, 8, 4, space, (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(space);
    if (!context) return image;
    UIGraphicsPushContext(context);
    [image drawInRect:CGRectMake(-2, -2, 10, 10)];      // điểm ở 1/5 từ góc trên bên trái
    UIGraphicsPopContext();
    CGContextRelease(context);
    if (pixel[3] < 40) return image;        // trong suốt ở đó là ảnh ghép của nhóm, cắt sẽ mất người
    CGFloat side = image.size.width * 0.76;
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
    format.scale = image.scale;
    return [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(side, side) format:format] imageWithActions:^(UIGraphicsImageRendererContext *c) {
        [image drawAtPoint:CGPointMake(-image.size.width * 0.12, 0)];
    }];
}

// Mỗi dòng có ảnh bên trái, chữ cao nhất bên phải ảnh là tên chat.
static void CHReadList(UIView *list) {
    if (((UIScrollView *)list).isDragging || ((UIScrollView *)list).isDecelerating) return;
    UIWindow *window = list.window;
    int saved = 0;
    for (UIView *cell in [(id)list visibleCells]) {
        if (saved >= 4) return;                     // chia nhỏ để không làm khựng app
        if (cell.bounds.size.width < 250 || cell.bounds.size.height > 110) continue;
        UIView *face = CHFindFace(cell, cell, 0);
        if (!face) continue;
        CGFloat edge = CGRectGetMaxX([face convertRect:face.bounds toView:window]) - 2;
        NSMutableArray *texts = [NSMutableArray array];
        int budget = 200;
        HTCollectText(cell, window, CGRectGetMaxY([cell convertRect:cell.bounds toView:window]), texts, &budget);
        NSString *name = nil;
        double top = INFINITY, left = INFINITY;
        for (NSArray *text in texts) {
            double y = [text[1] doubleValue], x = [text[2] doubleValue];
            if (x < edge) continue;
            if (y < top - 4 || (fabs(y - top) <= 4 && x < left)) { top = y; left = x; name = text[0]; }
        }
        if (!name || [sDone containsObject:CHFacePath(sApp, name)]) continue;
        BOOL group = CHSmallPhotos(face, face.bounds.size.width, 0) >= 2;
        UIImage *image = group ? nil : HTPhotoInside(face, 0);
        BOOL original = HTLooksLikePhoto(image);
        if (!original) image = CHPicture(face);
        if (!HTLooksLikePhoto(image)) continue;
        CHSave(sZalo || group ? image : CHWithoutTime(HTWithoutDot(image, NO)), name);
        saved++;
    }
}

#pragma mark - Nhìn màn hình

static void CHLook(void) {
    UIWindowScene *scene = nil;
    for (UIScene *item in UIApplication.sharedApplication.connectedScenes) {
        if ([item isKindOfClass:UIWindowScene.class] && item.activationState == UISceneActivationStateForegroundActive) scene = (UIWindowScene *)item;
    }
    if (!scene) return;

    NSString *name = nil, *link = nil;
    UIImage *(^photo)(void) = nil;
    if (sZalo ? CHZaloChat(scene, &name, &link) : CHMessChat(scene, &name, &photo)) {
        name = HTCleanTitle(name ?: @"");
        if (!name) return;
        // Ảnh trong chat rõ hơn ảnh ở danh sách, nên mỗi chat được lấy lại một lần.
        static NSMutableSet *best;
        if (!best) best = [NSMutableSet set];
        if (![best containsObject:name]) {
            UIImage *image = photo ? photo() : nil;
            if (link) CHDownload(link, name);
            else if (image) CHSave(image, name);
            if (link || image || ![sLastName isEqualToString:name]) sTries = 0;
            if (link || image || ++sTries > 12) [best addObject:name];
        }
        sLastName = name;
        UIViewController *controller = sZalo ? CHZaloController(scene) : CHMessController(scene);
        BOOL group = sZalo && CHZaloIsGroup(controller);
        NSDictionary *(^direct)(UIView *) = ^(UIView *row) { return CHZaloRow(row, controller, group); };
        CHReadHistory(sApp, name, sZalo ? @(group) : nil, controller, sZalo ? direct : nil);
        return;
    }
    static int turn;
    if (++turn % 3) return;         // danh sách chat không cần xem dày như trong chat
    NSMutableArray<UIView *> *lists = [NSMutableArray array];
    int budget = 1500;
    for (UIWindow *window in scene.windows) if (!window.hidden) CHFindLists(window, lists, &budget);
    for (UIView *list in lists) CHReadList(list);
}

__attribute__((constructor)) static void CHFacesInit(void) {
    @autoreleasepool {
        sApp = NSBundle.mainBundle.bundleIdentifier;
        sZalo = [sApp isEqualToString:@"vn.com.vng.zingalo"];
        // Không chạy trong tiện ích mở rộng của app.
        if ([NSBundle.mainBundle.bundlePath hasSuffix:@".appex"]) return;
        sDone = [NSMutableSet set];
        sLoading = [NSMutableSet set];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 4 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
            [NSTimer scheduledTimerWithTimeInterval:0.6 repeats:YES block:^(NSTimer *timer) {
                if (UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return;
                @try { CHLook(); } @catch (NSException *exception) {
                    NSLog(@"[ChatHTPN] Dừng lấy ảnh: %@", exception);
                    [timer invalidate];
                }
            }];
        });
    }
}
