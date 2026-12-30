#import <Foundation/Foundation.h>

// Ảnh đại diện mà phần chạy trong Zalo/Messenger lưu cho phần bong bóng đọc.
// Tên file là mã băm của "app|tên chat", không ghi tên người ra ngoài.
static NSString *const kCHFaceFolder = @"/var/jb/var/mobile/Documents/HTPN-Chat";
#define CH_FACE_NOTE "com.htpn.chathtpn/face"

static inline NSString *CHFacePath(NSString *app, NSString *name) {
    name = [name stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].precomposedStringWithCanonicalMapping;
    NSData *data = [[NSString stringWithFormat:@"%@|%@", app, name] dataUsingEncoding:NSUTF8StringEncoding];
    const uint8_t *bytes = data.bytes;
    uint64_t hash = 14695981039346656037ULL;
    for (NSUInteger i = 0; i < data.length; i++) hash = (hash ^ bytes[i]) * 1099511628211ULL;
    return [kCHFaceFolder stringByAppendingFormat:@"/%016llx.jpg", hash];
}
