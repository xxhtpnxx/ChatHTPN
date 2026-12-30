#import <UIKit/UIKit.h>

// Bong bóng nổi và khung chat. Chỉ gọi trên main thread.
@interface CHBubbles : NSObject
+ (instancetype)shared;
- (void)refresh;            // gọi khi dữ liệu, cài đặt hoặc trạng thái khóa đổi
- (void)collapse;
- (void)reveal;             // hiện lại sau khi bấm Ẩn tất cả
@end
