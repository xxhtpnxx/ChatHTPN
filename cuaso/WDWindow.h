#import <UIKit/UIKit.h>

// Cửa sổ nổi chứa app thật.
@interface WDWindow : NSObject
+ (instancetype)shared;
- (void)refresh;        // bật/tắt theo Cài đặt và trạng thái khóa máy
- (void)toggleHidden;   // cử chỉ trên thanh trạng thái
@end

void WDInstallStatusGesture(void);
