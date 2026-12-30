#import <Foundation/Foundation.h>

// Thư mục chung giữa phần bong bóng (SpringBoard) và phần chạy trong Zalo/Messenger.
// Tên file là mã băm của "app|tên chat":
//   <mã>-2.jpg    ảnh đại diện
//   <mã>.a.json   tin đọc được trong app, kèm tên chat và có phải nhóm không
//   <mã>.n.json   tin từng đến bong bóng
//   <mã>-*.m.jpg ảnh, file, sticker trong tin nhắn
//   <mã>.x        chat đã tắt bong bóng, không lưu tin
//   luu-tin       có file này thì mới được lưu tin nhắn
static NSString *const kCHFolder = @"/var/jb/var/mobile/Documents/HTPN-Chat";
#define CH_FACE_NOTE "com.htpn.chathtpn/face"
#define CH_META_NOTE "com.htpn.chathtpn/meta"
// Thanh nhập trong app: bong bóng ghi nhap.json rồi gọi OPEN, app ghi gui.json rồi gọi SEND.
#define CH_INPUT_OPEN "com.htpn.chathtpn/input-open"
#define CH_INPUT_CLOSE "com.htpn.chathtpn/input-close"
#define CH_INPUT_SEND "com.htpn.chathtpn/input-send"
#define CH_INPUT_HEIGHT "com.htpn.chathtpn/input-height"
// Trả lời: bong bóng ghi tra-loi.json rồi gọi ASK, app ghi tra-loi-xong.json rồi gọi DONE.
#define CH_REPLY_ASK "com.htpn.chathtpn/reply-ask"
#define CH_REPLY_DONE "com.htpn.chathtpn/reply-done"
#define CH_MEDIA_TEXT @"[Ảnh hoặc tệp]"
#define CH_FILE_MARK @"📎 "
#define CH_MAX_SAVED 200
#define CH_MAX_AGE (30 * 86400.0)

// Tên trong danh sách chat có thể kèm icon nhóm (ký tự U+FFFC) và khoảng trắng lạ.
static inline NSString *CHCleanName(NSString *name) {
    NSMutableCharacterSet *odd = [NSMutableCharacterSet characterSetWithCharactersInString:@"\uFFFC\u200B\u200E\u200F\u2060\uFEFF"];
    name = [[name componentsSeparatedByCharactersInSet:odd] componentsJoinedByString:@""];
    NSMutableArray *words = [NSMutableArray array];
    for (NSString *word in [name componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]) if (word.length) [words addObject:word];
    return [words componentsJoinedByString:@" "].precomposedStringWithCanonicalMapping;
}

static inline NSString *CHChatFile(NSString *app, NSString *name, NSString *suffix) {
    name = CHCleanName(name);
    NSData *data = [[NSString stringWithFormat:@"%@|%@", app, name] dataUsingEncoding:NSUTF8StringEncoding];
    const uint8_t *bytes = data.bytes;
    uint64_t hash = 14695981039346656037ULL;
    for (NSUInteger i = 0; i < data.length; i++) hash = (hash ^ bytes[i]) * 1099511628211ULL;
    return [kCHFolder stringByAppendingFormat:@"/%016llx%@", hash, suffix];
}

static inline NSString *CHFacePath(NSString *app, NSString *name) { return CHChatFile(app, name, @"-2.jpg"); }
static inline NSString *CHHistoryMarker(void) { return [kCHFolder stringByAppendingPathComponent:@"luu-tin"]; }

static inline NSDictionary *CHReadJSON(NSString *path) {
    NSData *data = [NSData dataWithContentsOfFile:path];
    id root = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
    return [root isKindOfClass:NSDictionary.class] ? root : nil;
}

static inline BOOL CHWriteJSON(NSDictionary *root, NSString *path) {
    NSData *data = [NSJSONSerialization dataWithJSONObject:root options:0 error:nil];
    return [data writeToFile:path options:NSDataWritingAtomic | NSDataWritingFileProtectionCompleteUntilFirstUserAuthentication error:nil];
}

// Mỗi tin: x chữ, m của mình (0/1), s người gửi, t giờ gửi (giây), i mã tin,
// p tên file ảnh. Chỉ x và m luôn có.
static inline NSArray<NSDictionary *> *CHSavedRows(NSDictionary *root) {
    NSMutableArray *rows = [NSMutableArray array];
    NSArray *list = root[@"messages"];
    if (![list isKindOfClass:NSArray.class]) return rows;
    for (NSDictionary *row in list) {
        if (![row isKindOfClass:NSDictionary.class] || ![row[@"x"] isKindOfClass:NSString.class]) continue;
        if (row[@"t"] && ![row[@"t"] isKindOfClass:NSNumber.class]) continue;
        if ((row[@"s"] && ![row[@"s"] isKindOfClass:NSString.class]) || (row[@"i"] && ![row[@"i"] isKindOfClass:NSString.class]) || (row[@"p"] && ![row[@"p"] isKindOfClass:NSString.class])) continue;
        if ([row[@"m"] isKindOfClass:NSNumber.class] == NO) continue;
        if (row[@"t"] && NSDate.date.timeIntervalSince1970 - [row[@"t"] doubleValue] > CH_MAX_AGE) continue;
        [rows addObject:row];
    }
    return rows;
}
