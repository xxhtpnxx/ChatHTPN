#import <UIKit/UIKit.h>

// Lấy màn hình đang chạy của một app để đưa vào cửa sổ nổi. Chỉ gọi trên main thread.
@interface WDHost : NSObject
@property (nonatomic, readonly) NSString *bundleID;
@property (nonatomic, readonly) UIView *appView;            // nil khi chưa sẵn sàng
@property (nonatomic, readonly) UIView *keyboardView;       // nil khi app không mở bàn phím
@property (nonatomic) CGSize size;                          // cỡ màn hình mà app được cấp
@property (nonatomic, copy) void (^onChange)(void);         // appView hoặc keyboardView đổi
@property (nonatomic, copy) void (^onEnd)(NSString *reason);     // app thoát, hoặc không mở được
- (instancetype)initWithBundleID:(NSString *)bundleID;
- (BOOL)wantsLightIcons;        // app đang muốn chữ trắng trên thanh trạng thái
- (void)start;
// Bàn phím thuộc về app trong khung (YES) hay trả lại app phía sau (NO).
- (void)takeKeyboard:(BOOL)take;
- (void)stopKeepingApp:(BOOL)keep;      // keep: app đang được mở toàn màn hình, đừng đẩy về nền
@end

void WDInstallHooks(void);
