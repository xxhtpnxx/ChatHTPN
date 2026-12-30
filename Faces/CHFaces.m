// Chạy trong Zalo và Messenger: thấy chat nào thì lưu ảnh đại diện chat đó cho bong bóng dùng.
// Không hook gì trong app, chỉ nhìn màn hình khi app đang mở.
#import "CHFaces.h"
#import "../CHFaceFile.h"
#import <notify.h>

static NSString *sApp;
static BOOL sZalo;
static NSMutableSet<NSString *> *sDone;         // đã lưu trong lần mở app này
static NSMutableSet<NSString *> *sLoading;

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
        if (![NSFileManager.defaultManager fileExistsAtPath:kCHFaceFolder]) return;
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
        UIImage *image = HTPhotoInside(face, 0);
        if (!HTLooksLikePhoto(image)) continue;
        CHSave(sZalo ? image : HTWithoutDot(image, NO), name);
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
        if (!name || [sDone containsObject:CHFacePath(sApp, name)]) return;
        if (link) CHDownload(link, name);
        else if (photo) CHSave(photo(), name);
        return;
    }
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
            [NSTimer scheduledTimerWithTimeInterval:1.5 repeats:YES block:^(NSTimer *timer) {
                if (UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return;
                @try { CHLook(); } @catch (NSException *exception) {
                    NSLog(@"[ChatHTPN] Dừng lấy ảnh: %@", exception);
                    [timer invalidate];
                }
            }];
        });
    }
}
