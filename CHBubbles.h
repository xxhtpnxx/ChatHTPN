#import <UIKit/UIKit.h>

// Bong bóng nổi và khung chat. Chỉ gọi trên main thread.
@interface CHBubbles : NSObject
+ (instancetype)shared;
- (void)refresh;            // gọi khi dữ liệu, cài đặt hoặc trạng thái khóa đổi
- (void)collapse;
- (void)inputHeightChanged:(CGFloat)height;   // thanh nhập trong app báo sang
- (void)inputSent;
- (void)reveal;             // hiện lại sau khi bấm Ẩn tất cả
@end
