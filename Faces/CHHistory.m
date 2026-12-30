#import "CHHistory.h"
#import "../CHFaceFile.h"
#import <notify.h>
#import <objc/runtime.h>

#pragma mark - Gộp tin

static BOOL CHSame(NSDictionary *a, NSDictionary *b) {
    if (a[@"i"] && b[@"i"]) return [a[@"i"] isEqual:b[@"i"]];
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
            for (NSDictionary *old in out) if (CHSame(old, row)) { known = YES; break; }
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
        NSArray *merged = keep && rows.count ? CHMerge(saved, rows) : nil;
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
    NSString *skip = @"^(đã (xem|gửi|nhận|chuyển|chỉnh sửa|thu hồi).*|đang gửi.*|seen.*|sent.*|delivered.*|edited|[0-9]{1,2}:[0-9]{2}( ?[ap]m)?|[0-9]+)$";
    if (text.length < 40 && [text rangeOfString:skip options:NSRegularExpressionSearch | NSCaseInsensitiveSearch].location != NSNotFound) return nil;
    return @{@"x": text, @"m": @(mine)};
}

void CHReadHistory(NSString *app, NSString *name, NSNumber *group, UIViewController *controller, NSDictionary *(^direct)(UIView *)) {
    UIScrollView *list = CHMessageList(controller);
    if (!list || list.isDragging || list.isDecelerating) return;
    // Danh sách đứng yên thì đọc thêm hai lần (chữ có thể hiện trễ) rồi thôi.
    static NSString *last;
    static int repeats;
    NSString *now = [NSString stringWithFormat:@"%@|%p|%.0f|%.0f|%lu", name, list, list.contentOffset.y, list.contentSize.height, (unsigned long)list.subviews.count];
    repeats = [now isEqualToString:last] ? repeats + 1 : 0;
    last = now;
    if (repeats > 2) return;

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
        if (row) [rows addObject:row];
    }
    CHStoreRows(app, name, group, rows);
}
