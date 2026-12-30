#import <UIKit/UIKit.h>

// Bong bóng thử và cửa sổ chứa app thật.
@interface WDWindow : NSObject
+ (instancetype)shared;
- (void)refresh;        // bật/tắt theo Cài đặt và trạng thái khóa máy
@end
