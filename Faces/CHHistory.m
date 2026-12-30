#import "CHHistory.h"
#import "CHFaces.h"
#import "../CHFaceFile.h"
#import <notify.h>
#import <objc/runtime.h>

#pragma mark - Gộp tin

// Mã dạng "h" + 16 số hex + chiều cao là dấu vân tay của ảnh. Ảnh nét dần lên thì lệch vài bit.
static BOOL CHSamePicture(NSString *a, NSString *b) {
    if ([a isEqualToString:b]) return YES;
    if (![a hasPrefix:@"h"] || ![b hasPrefix:@"h"] || a.length < 18 || b.length < 18) return NO;
    if (labs([a substringFromIndex:17].integerValue - [b substringFromIndex:17].integerValue) > 2) return NO;
    uint64_t x = strtoull([a substringWithRange:NSMakeRange(1, 16)].UTF8String, NULL, 16), y = strtoull([b substringWithRange:NSMakeRange(1, 16)].UTF8String, NULL, 16);
    return __builtin_popcountll(x ^ y) <= 6;
}

// Bổ sung cho tin đã lưu những gì lần này mới biết: ảnh, và lúc thấy trong app. nil nếu không có gì thêm.
static NSDictionary *CHJoin(NSDictionary *old, NSDictionary *row) {
    BOOL picture = row[@"p"] && !old[@"p"], seen = row[@"c"] && !old[@"c"];
    if (!picture && !seen) return nil;
    NSMutableDictionary *both = old.mutableCopy;
    if (picture) {
        both[@"p"] = row[@"p"];
        both[@"x"] = row[@"x"];
    }
    if (seen) both[@"c"] = row[@"c"];
    return both;
}

static BOOL CHSame(NSDictionary *a, NSDictionary *b) {
    if (a[@"i"] && b[@"i"]) return [a[@"m"] isEqual:b[@"m"]] && CHSamePicture(a[@"i"], b[@"i"]);
    if (![a[@"x"] isEqual:b[@"x"]] || ![a[@"m"] isEqual:b[@"m"]]) return NO;
    return !a[@"t"] || !b[@"t"] || fabs([a[@"t"] doubleValue] - [b[@"t"] doubleValue]) < 3;
}

static BOOL CHTimed(NSArray<NSDictionary *> *rows) {
    for (NSDictionary *row in rows) if (!row[@"t"]) return NO;
    return YES;
}

// seen: tin đang thấy, theo thứ tự trên xuống. Trả về nil nếu không có gì mới.
static NSArray *CHMerge(NSArray<NSDictionary *> *saved, NSArray<NSDictionary *> *seen) {
    NSMutableArray<NSDictionary *> *out = saved.mutableCopy;
    BOOL changed = NO;
    if (CHTimed(saved) && CHTimed(seen)) {
        for (NSDictionary *row in seen) {
            BOOL known = NO;
            for (NSUInteger i = 0; i < out.count; i++) if (CHSame(out[i], row)) {
                known = YES;
                NSDictionary *both = CHJoin(out[i], row);
                if (both) { out[i] = both; changed = YES; }
                break;
            }
            if (known) continue;
            NSUInteger at = out.count;
            while (at > 0 && [out[at - 1][@"t"] doubleValue] > [row[@"t"] doubleValue]) at--;
            [out insertObject:row atIndex:at];
            changed = YES;
        }
    } else {
        // Không có giờ thì dựa vào thứ tự: tin mới thấy nằm cạnh tin đã biết nào thì chèn vào cạnh đó.
        NSInteger position = -1;
        NSMutableArray *before = [NSMutableArray array];
        for (NSDictionary *row in seen) {
            NSInteger found = -1;
            if (position < 0) {
                for (NSInteger i = (NSInteger)out.count - 1; i >= 0; i--) if (CHSame(out[i], row)) { found = i; break; }
            } else {
                for (NSInteger i = position + 1; i < (NSInteger)out.count; i++) if (CHSame(out[i], row)) { found = i; break; }
            }
            if (found >= 0) {
                if (position < 0 && before.count) {
                    [out insertObjects:before atIndexes:[NSIndexSet indexSetWithIndexesInRange:NSMakeRange(found, before.count)]];
                    found += before.count;
                    [before removeAllObjects];
                    changed = YES;
                }
                NSDictionary *both = CHJoin(out[found], row);
                if (both) { out[found] = both; changed = YES; }
                position = found;
            } else if (position < 0) {
                [before addObject:row];
            } else {
                [out insertObject:row atIndex:++position];
                changed = YES;
            }
        }
        if (before.count) {
            [out addObjectsFromArray:before];
            changed = YES;
        }
    }
    if (!changed) return nil;
    if (out.count > CH_MAX_SAVED) [out removeObjectsInRange:NSMakeRange(0, out.count - CH_MAX_SAVED)];
    return out;
}

static void CHStoreRows(NSString *app, NSString *name, NSNumber *group, NSArray *rows) {
    static dispatch_queue_t queue;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ queue = dispatch_queue_create("com.htpn.chathtpn.history", DISPATCH_QUEUE_SERIAL); });
    dispatch_async(queue, ^{
        NSFileManager *files = NSFileManager.defaultManager;
        if (![files fileExistsAtPath:kCHFolder]) return;        // tweak đang tắt
        BOOL keep = [files fileExistsAtPath:CHHistoryMarker()] && ![files fileExistsAtPath:CHChatFile(app, name, @".x")];
        NSString *path = CHChatFile(app, name, @".a.json");
        NSDictionary *old = CHReadJSON(path);
        NSArray *saved = CHSavedRows(old);
        NSMutableArray *clean = [NSMutableArray array];
        for (NSDictionary *row in keep ? rows : @[]) {
            NSData *picture = row[@"data"];
            NSMutableDictionary *copy = row.mutableCopy;
            [copy removeObjectsForKeys:@[@"data", @"again", @"u"]];
            if (picture) {
                NSString *target = CHChatFile(app, name, [NSString stringWithFormat:@"-%@.m.jpg", row[@"i"]]);
                BOOL there = (![row[@"again"] boolValue] && [files fileExistsAtPath:target]) || [picture writeToFile:target options:NSDataWritingAtomic | NSDataWritingFileProtectionCompleteUntilFirstUserAuthentication error:nil];
                if (there) copy[@"p"] = target.lastPathComponent;
            }
            NSURL *link = !copy[@"p"] && row[@"u"] && row[@"i"] ? [NSURL URLWithString:row[@"u"]] : nil;
            if (link) {
                NSString *target = CHChatFile(app, name, [NSString stringWithFormat:@"-%@.m.jpg", row[@"i"]]);
                static NSMutableSet *failed;
                if (!failed) failed = [NSMutableSet set];
                BOOL there = [files fileExistsAtPath:target];
                if (!there && ![failed containsObject:target]) {
                    NSData *data = [NSData dataWithContentsOfURL:link options:0 error:nil];        // đang ở hàng đợi nền
                    UIImage *image = data.length < 15 * 1024 * 1024 ? [UIImage imageWithData:data] : nil;
                    CGFloat most = MAX(image.size.width, image.size.height);
                    if (image && most >= 30) {
                        CGFloat scale = MIN(1, 640 / most);
                        CGSize size = CGSizeMake(MAX(1, round(image.size.width * scale)), MAX(1, round(image.size.height * scale)));
                        UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
                        format.scale = 1;
                        UIImage *small = [[[UIGraphicsImageRenderer alloc] initWithSize:size format:format] imageWithActions:^(UIGraphicsImageRendererContext *context) {
                            [image drawInRect:CGRectMake(0, 0, size.width, size.height)];
                        }];
                        there = [UIImageJPEGRepresentation(small, 0.82) writeToFile:target atomically:YES];
                    }
                    if (!there) [failed addObject:target];
                    dispatch_async(dispatch_get_main_queue(), ^{ CHNote([NSString stringWithFormat:@"tải ảnh từ link: %d", there]); });
                }
                if (there) copy[@"p"] = target.lastPathComponent;
            }
            copy[@"c"] = @(NSDate.date.timeIntervalSince1970);     // lúc thấy trong app
            [clean addObject:copy];
        }
        NSArray *merged = clean.count ? CHMerge(saved, clean) : nil;
        BOOL sameGroup = !group || [old[@"group"] isEqual:group];
        if (old && !merged && sameGroup) return;
        NSMutableDictionary *root = [@{@"app": app, @"name": name, @"messages": merged ?: saved} mutableCopy];
        root[@"group"] = group ?: old[@"group"];
        if (CHWriteJSON(root, path) && (!old || !sameGroup)) notify_post(CH_META_NOTE);
    });
}

#pragma mark - Danh sách tin trên màn hình (cách tìm lấy từ HTPhoneScan.m của ZaloHTPN/MessHTPN)

static UIScrollView *CHMessageList(UIViewController *vc) {
    static __weak UIViewController *lastVC;
    static __weak UIScrollView *lastList;
    UIScrollView *known = lastList;
    if (vc == lastVC && known.window && !known.hidden && known.bounds.size.height > 250) return known;
    UIScrollView *best = nil;
    NSMutableArray<UIView *> *queue = [NSMutableArray arrayWithObject:vc.view];
    for (NSUInteger i = 0; i < queue.count && i < 800; i++) {
        UIView *v = queue[i];
        if (v.hidden) continue;
        if ([v isKindOfClass:UIScrollView.class] && v.bounds.size.height > 250 && v.bounds.size.width > vc.view.bounds.size.width * 0.6) {
            if (v.bounds.size.height > best.bounds.size.height) best = (UIScrollView *)v;
            continue;
        }
        [queue addObjectsFromArray:v.subviews];
    }
    lastVC = vc;
    lastList = best;
    return best;
}

static NSString *CHTextOf(UIView *view) {
    for (NSString *name in @[@"text", @"attributedText"]) {
        SEL sel = NSSelectorFromString(name);
        NSMethodSignature *sig = [view respondsToSelector:sel] ? [view methodSignatureForSelector:sel] : nil;
        if (!sig || sig.numberOfArguments != 2 || sig.methodReturnType[0] != '@') continue;
        id value = ((id (*)(id, SEL))[view methodForSelector:sel])(view, sel);
        if ([value isKindOfClass:NSAttributedString.class]) value = [value string];
        if ([value isKindOfClass:NSString.class] && [value length]) return value;
    }
    return nil;
}

static void CHLongest(UIView *view, UIScrollView *list, NSString **text, BOOL *mine, int *budget) {
    if (view.hidden || view.alpha < 0.05 || --*budget < 0) return;
    NSString *found = [CHTextOf(view) stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (found.length > (*text).length) {
        CGRect r = [view convertRect:view.bounds toView:list.superview];
        CGFloat left = CGRectGetMinX(r) - CGRectGetMinX(list.frame), right = CGRectGetMaxX(list.frame) - CGRectGetMaxX(r);
        BOOL middle = CGRectGetWidth(r) > list.bounds.size.width * 0.85 || fabs(left - right) < 12;     // ngày giờ, thông báo hệ thống
        if (!middle) { *text = found; *mine = left > right; }
    }
    for (UIView *sub in view.subviews) CHLongest(sub, list, text, mine, budget);
}

// Dùng khi không đọc thẳng được đối tượng tin nhắn: lấy đoạn chữ dài nhất trong dòng.
static NSDictionary *CHGuessRow(UIView *row, UIScrollView *list) {
    NSString *text = nil;
    BOOL mine = NO;
    int budget = 200;
    CHLongest(row, list, &text, &mine, &budget);
    if (!text.length || text.length > 4000) return nil;
    NSString *skip = @"^(đã (xem|gửi|nhận|chuyển|chỉnh sửa|thu hồi).*|đang gửi.*|seen.*|sent.*|delivered.*|edited|[0-9]+ (ảnh|photos?|video|videos)|[0-9]{1,2}:[0-9]{2}( ?[ap]m)?|[0-9]+)$";
    if (text.length < 40 && [text rangeOfString:skip options:NSRegularExpressionSearch | NSCaseInsensitiveSearch].location != NSNotFound) return nil;
    return @{@"x": text, @"m": @(mine)};
}

#pragma mark - Ảnh, file, sticker: chụp đúng khung đó trên màn hình nên trông y như trong app

static void CHBiggest(UIView *view, UIView *row, CGRect *best, int *budget) {
    if (view.hidden || view.alpha < 0.05 || --*budget < 0) return;
    CGRect r = CGRectIntersection([view convertRect:view.bounds toView:row], row.bounds);
    if (view != row && !CGRectIsNull(r) && r.size.width >= 60 && r.size.width <= row.bounds.size.width * 0.86 && r.size.height >= 40 &&
        r.size.width * r.size.height > best->size.width * best->size.height) *best = r;
    for (UIView *sub in view.subviews) CHBiggest(sub, row, best, budget);
}

// Dòng có ảnh to thật sự (không phải avatar hay icon).
static BOOL CHHasBigImage(UIView *view, int depth, int *budget) {
    if (depth > 14 || view.hidden || view.alpha < 0.05 || --*budget < 0) return NO;
    if (view.bounds.size.width >= 90 && view.bounds.size.height >= 90) {
        if ([view isKindOfClass:UIImageView.class] && ((UIImageView *)view).image) return YES;
        id contents = view.layer.contents;
        if (contents && CFGetTypeID((__bridge CFTypeRef)contents) == CGImageGetTypeID()) return YES;
        if (contents && [NSStringFromClass(view.class) rangeOfString:@"image|photo|media|video|sticker" options:NSRegularExpressionSearch | NSCaseInsensitiveSearch].location != NSNotFound) return YES;
    }
    for (UIView *sub in view.subviews) if (CHHasBigImage(sub, depth + 1, budget)) return YES;
    return NO;
}

// Khung còn trống thì mọi điểm gần như cùng một màu. Tệp chỉ có icon và chữ vẫn được tính là có nội dung.
static BOOL CHHasContent(UIImage *image) {
    enum { N = 24 };
    uint8_t px[N * N] = {0};
    CGColorSpaceRef gray = CGColorSpaceCreateDeviceGray();
    CGContextRef context = CGBitmapContextCreate(px, N, N, 8, N, gray, (CGBitmapInfo)kCGImageAlphaNone);
    CGColorSpaceRelease(gray);
    if (!context) return NO;
    UIGraphicsPushContext(context);
    [image drawInRect:CGRectMake(0, 0, N, N)];
    UIGraphicsPopContext();
    CGContextRelease(context);
    int low = 255, high = 0;
    for (int y = 4; y < N - 4; y++) for (int x = 4; x < N - 4; x++) {
        low = MIN(low, px[y * N + x]);
        high = MAX(high, px[y * N + x]);
    }
    return high - low > 14;
}

// Ghi lại vì sao chụp được hay không, để dò lỗi. Không ghi nội dung tin.
void CHNote(NSString *line) {
    static int count;
    if (++count > 40) return;
    NSString *path = [kCHFolder stringByAppendingPathComponent:[NSString stringWithFormat:@"do-%@.txt", NSBundle.mainBundle.bundleIdentifier]];
    if (count == 1) [NSData.data writeToFile:path atomically:NO];
    NSFileHandle *handle = [NSFileHandle fileHandleForWritingAtPath:path];
    [handle seekToEndReturningOffset:nil error:nil];
    [handle writeData:[[line stringByAppendingString:@"\n"] dataUsingEncoding:NSUTF8StringEncoding] error:nil];
    [handle closeAndReturnError:nil];
}

static NSString *CHMark(UIImage *image) {
    enum { N = 8 };
    uint8_t px[N * N] = {0};
    CGColorSpaceRef gray = CGColorSpaceCreateDeviceGray();
    CGContextRef context = CGBitmapContextCreate(px, N, N, 8, N, gray, (CGBitmapInfo)kCGImageAlphaNone);
    CGColorSpaceRelease(gray);
    if (!context) return nil;
    UIGraphicsPushContext(context);
    [image drawInRect:CGRectMake(0, 0, N, N)];
    UIGraphicsPopContext();
    CGContextRelease(context);
    int sum = 0;
    for (int i = 0; i < N * N; i++) sum += px[i];
    uint64_t bits = 0;
    for (int i = 0; i < N * N; i++) if (px[i] * N * N > sum) bits |= 1ULL << i;
    return [NSString stringWithFormat:@"h%016llx%.0f", bits, image.size.height];
}

// App vẽ thẳng lên cả dòng nên không có khung riêng: so từng điểm với màu nền ở mép để tìm vùng có nội dung.
static CGRect CHDrawnBox(UIView *view, BOOL mine) {
    int w = (int)view.bounds.size.width, h = (int)view.bounds.size.height;
    if (w < 100 || h < 30 || h > 3000) return CGRectZero;
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
    format.scale = 1;
    UIImage *whole = [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(w, h) format:format] imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [view drawViewHierarchyInRect:view.bounds afterScreenUpdates:NO];
    }];
    NSMutableData *data = [NSMutableData dataWithLength:(NSUInteger)w * h * 4];
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(data.mutableBytes, w, h, 8, w * 4, space, (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(space);
    if (!context) return CGRectZero;
    CGContextDrawImage(context, CGRectMake(0, 0, w, h), whole.CGImage);     // dòng đầu của vùng nhớ là mép trên ảnh
    CGContextRelease(context);
    const uint8_t *px = data.bytes;
    // Mép đối diện với bên có tin luôn là nền. Tin của người khác thì bỏ cột avatar bên trái.
    int edge = mine ? 3 : w - 4, from = mine ? 0 : 50, to = w - 1;
    int left = w, right = -1, top = h, bottom = -1;
    for (int y = 0; y < h; y++) {
        const uint8_t *back = px + (y * w + edge) * 4;
        int hits = 0, first = w, last = -1;
        for (int x = from; x <= to; x++) {
            const uint8_t *p = px + (y * w + x) * 4;
            if (abs(p[0] - back[0]) + abs(p[1] - back[1]) + abs(p[2] - back[2]) + abs(p[3] - back[3]) < 36) continue;
            hits++;
            first = MIN(first, x);
            last = MAX(last, x);
        }
        if (hits < 20) continue;        // vài điểm lẻ là bóng đổ hoặc giờ gửi
        left = MIN(left, first);
        right = MAX(right, last);
        top = MIN(top, y);
        bottom = MAX(bottom, y);
    }
    CGRect box = CGRectMake(left, top, right - left + 1, bottom - top + 1);
    return right > left && box.size.width >= 50 && box.size.height >= 30 ? box : CGRectZero;
}

static NSDictionary *CHMediaRow(UIView *view, UIScrollView *list, NSDictionary *known) {
    CGRect box = CGRectZero;
    int budget = 300;
    CHBiggest(view, view, &box, &budget);
    NSString *how = @"khung";
    if (box.size.width < 60) {
        box = CHDrawnBox(view, [known[@"m"] boolValue]);
        how = @"vùng vẽ";
    }
    if (box.size.width < 50) {
        CHNote([NSString stringWithFormat:@"%@ %@: không thấy khung nội dung", view.class, NSStringFromCGSize(view.bounds.size)]);
        return nil;
    }
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
    format.scale = 2;
    format.opaque = YES;
    UIImage *image = [[[UIGraphicsImageRenderer alloc] initWithSize:box.size format:format] imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [UIColor.whiteColor setFill];
        [context fillRect:CGRectMake(0, 0, box.size.width, box.size.height)];
        [view drawViewHierarchyInRect:CGRectOffset(view.bounds, -box.origin.x, -box.origin.y) afterScreenUpdates:NO];
    }];
    BOOL ready = CHHasContent(image);
    CHNote([NSString stringWithFormat:@"%@ %@: " @"%@ %@, có hình=%d, có mã=%d", view.class, NSStringFromCGSize(view.bounds.size), how, NSStringFromCGRect(box), ready, known[@"i"] != nil]);
    if (!ready) return nil;           // chưa tải xong, còn khung trống
    NSMutableDictionary *row = known ? known.mutableCopy : [@{@"x": CH_MEDIA_TEXT} mutableCopy];
    if (!known) {
        CGRect r = [view convertRect:box toView:list.superview];
        CGFloat left = CGRectGetMinX(r) - CGRectGetMinX(list.frame), right = CGRectGetMaxX(list.frame) - CGRectGetMaxX(r);
        if (fabs(left - right) < 12) return nil;
        row[@"m"] = @(left > right);
    }
    if (!row[@"i"]) row[@"i"] = CHMark(image);
    NSData *data = UIImageJPEGRepresentation(image, 0.8);
    if (!row[@"i"] || !data) return nil;
    row[@"data"] = data;
    return row;
}

void CHReadHistory(NSString *app, NSString *name, NSNumber *group, UIViewController *controller, NSDictionary *(^direct)(UIView *)) {
    UIScrollView *list = CHMessageList(controller);
    if (!list || list.isDragging || list.isDecelerating) return;
    // Danh sách đứng yên thì đọc thêm vài lần (chữ và ảnh có thể hiện trễ) rồi thôi.
    static NSString *last;
    static int repeats;
    NSString *now = [NSString stringWithFormat:@"%@|%p|%.0f|%.0f|%lu", name, list, list.contentOffset.y, list.contentSize.height, (unsigned long)list.subviews.count];
    repeats = [now isEqualToString:last] ? repeats + 1 : 0;
    last = now;
    if (repeats > 6 || (repeats > 1 && repeats < 6)) return;       // lần đầu, lần kế, và lần chót khi ảnh đã nét

    NSMutableArray<UIView *> *views = [NSMutableArray array];
    for (UIView *view in list.subviews) {
        if (!view.hidden && CGRectIntersectsRect([view convertRect:view.bounds toView:list], list.bounds)) [views addObject:view];
    }
    [views sortUsingComparator:^NSComparisonResult(UIView *a, UIView *b) {
        CGFloat ya = CGRectGetMinY([a convertRect:a.bounds toView:list.superview]), yb = CGRectGetMinY([b convertRect:b.bounds toView:list.superview]);
        return ya < yb ? NSOrderedAscending : ya > yb ? NSOrderedDescending : NSOrderedSame;
    }];
    NSMutableArray *rows = [NSMutableArray array];
    for (UIView *view in views) {
        NSDictionary *row = direct ? direct(view) : CHGuessRow(view, list);
        int budget = 300;
        BOOL media = [row[@"x"] hasPrefix:CH_MEDIA_TEXT] || [row[@"x"] hasPrefix:CH_FILE_MARK] || CHHasBigImage(view, 0, &budget);
        if (media && (repeats > 0 || row[@"i"])) {
            CGRect frame = [view convertRect:view.bounds toView:list], seen = CGRectIntersection(frame, list.bounds);
            BOOL enough = seen.size.height >= frame.size.height * 0.9 || frame.size.height > list.bounds.size.height * 0.7;
            NSMutableDictionary *picture = enough ? [CHMediaRow(view, list, direct ? row : nil) mutableCopy] : nil;
            if (picture && repeats == 6) picture[@"again"] = @YES;
            row = picture ?: row;
        } else if (media && !direct) {
            row = nil;          // đợi lần sau chụp, đừng lưu dòng chữ phụ như "5 ảnh"
        }
        if (row) [rows addObject:row];
    }
    CHStoreRows(app, name, group, rows);
}
