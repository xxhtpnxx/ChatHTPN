#import <UIKit/UIKit.h>

// Gọi API private an toàn: không có hàm hoặc sai kiểu thì trả nil/0 thay vì làm crash.
id CHGet(id object, NSString *selectorName);
NSInteger CHGetInteger(id object, NSString *selectorName, NSInteger fallback);
NSString *CHString(id value);

// Ghi vào /var/mobile/Library/Preferences/ChatHTPN.log. Không ghi nội dung tin nhắn.
void CHLog(NSString *format, ...) NS_FORMAT_FUNCTION(1, 2);

BOOL CHDeviceLocked(void);
NSString *CHFrontmostApp(void);               // nil khi đang ở màn hình chính
void CHLogMethods(id object, NSString *pattern);        // ghi tên các hàm khớp mẫu, để dò lỗi
NSString *CHAppName(NSString *bundleID);
UIImage *CHAppIcon(NSString *bundleID);
void CHOpenApp(NSString *bundleID);
void CHWakeApp(NSString *bundleID);         // đánh thức app ở nền, không chuyển màn hình
// Ô nhập của hệ thống, luôn có bàn phím. completion nhận nil nếu bị huỷ.
@interface CHPrompt : NSObject
+ (instancetype)askTitle:(NSString *)title message:(NSString *)message text:(NSString *)text completion:(void (^)(NSString *text))completion;
- (void)cancel;
@end
extern NSString *const CHPromptPlaceholder;      // để tìm ra ô nhập đó trong SpringBoard

@interface CHPrefs : NSObject
+ (void)reload;
@property (class, readonly) BOOL enabled;
@property (class, readonly) CGFloat bubbleSize;
@property (class, readonly) NSInteger theme;     // 0 tối, 1 sáng xanh, 2 đen tím, 3 như app
@property (class, readonly) BOOL savesHistory;
@property (class, readonly) BOOL showsUsers;
@property (class, readonly) BOOL showsGroups;
+ (BOOL)allowsApp:(NSString *)bundleID;

// Lọc theo từng chat. key là "app|tên".
+ (BOOL)allowsChat:(NSString *)key group:(BOOL)group;
+ (void)setRule:(BOOL)allowed forChat:(NSString *)key;
+ (NSArray<NSString *> *)blockedChats;

// Các chat đã gặp, để trang Cài đặt liệt kê. group nil nếu chưa chắc.
+ (NSNumber *)groupOfChat:(NSString *)key;
+ (NSInteger)countNamePrefix:(NSString *)key;           // số lần tin có dạng "Tên: nội dung"
+ (void)rememberChat:(NSString *)key app:(NSString *)app name:(NSString *)name group:(NSNumber *)group prefix:(BOOL)prefix;
@end
