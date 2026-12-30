#import <UIKit/UIKit.h>

// Gọi API private an toàn: không có hàm hoặc sai kiểu thì trả nil/0 thay vì làm crash.
id CHGet(id object, NSString *selectorName);
NSInteger CHGetInteger(id object, NSString *selectorName, NSInteger fallback);
NSString *CHString(id value);

// Ghi vào /var/mobile/Library/Preferences/ChatHTPN.log. Không ghi nội dung tin nhắn.
void CHLog(NSString *format, ...) NS_FORMAT_FUNCTION(1, 2);

BOOL CHDeviceLocked(void);
NSString *CHFrontmostApp(void);
NSString *CHAppName(NSString *bundleID);
UIImage *CHAppIcon(NSString *bundleID);
void CHOpenApp(NSString *bundleID);

@interface CHPrefs : NSObject
+ (void)reload;
@property (class, readonly) BOOL enabled;
@property (class, readonly) CGFloat bubbleSize;
@property (class, readonly) NSInteger theme;     // 0 tối, 1 sáng xanh, 2 đen tím
+ (BOOL)allowsApp:(NSString *)bundleID;
@end
