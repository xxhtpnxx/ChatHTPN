# ChatHTPN

Bong bóng chat nổi kiểu Android cho iOS 16 rootless. Mặc định bật cho Zalo và Messenger.

- Chạm bong bóng để xem các tin vừa nhận, trả lời nhanh nếu app có nút Trả lời trong thông báo.
- Kéo để di chuyển, thả vào dấu X để tắt.
- Lọc riêng từng nhóm, từng người; xem lại tin cũ đã lưu.

Push lên `main` sẽ tự build và đăng `.deb` lên Releases, DebHTPN tự nhận.

## Dữ liệu trên máy

Mọi thứ nằm trong `/var/jb/var/mobile/Documents/HTPN-Chat`, không gửi đi đâu và **không có mật khẩu**:

- Ảnh đại diện của các chat từng thấy trong Zalo, Messenger. Khách trong ZaloHTPN/MessHTPN thì dùng luôn ảnh ở `HTPN-Chung`.
- Tin từng đến bong bóng và tin đang hiện khi mở chat, tối đa 200 tin mỗi chat, 30 ngày. Tắt hoặc xoá trong Cài đặt > ChatHTPN.

Chat đã tắt bong bóng thì không lưu tin.
