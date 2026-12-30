#import <UIKit/UIKit.h>

UIViewController *CHZaloController(UIWindowScene *scene);
UIViewController *CHMessController(UIWindowScene *scene);
// Một dòng trong danh sách tin của Zalo, nil nếu không phải tin nhắn.
NSDictionary *CHZaloRow(UIView *row, UIViewController *controller, BOOL group);
BOOL CHZaloIsGroup(UIViewController *controller);

// Đọc các tin đang hiện và gộp vào file. group: nil nếu không biết.
void CHReadHistory(NSString *app, NSString *name, NSNumber *group, UIViewController *controller, NSDictionary *(^direct)(UIView *row));

// Ghi vào file dò lỗi, tối đa 40 dòng mỗi lần mở app. Không ghi nội dung tin.
void CHNote(NSString *line);
