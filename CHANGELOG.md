# Changelog

## v0.2

| Vấn đề ở v0.1 | Thay đổi |
| --- | --- |
| Restore đụng toàn bộ nhóm file, kể cả vanilla | Giới hạn theo ID trong ZIP, xác nhận khi có dữ liệu cũ và hỗ trợ backup theo ID đã biết bằng `-ProfileId`. |
| Backup có mật khẩu AP và thiết lập game toàn cục | Giữ danh sách file cụ thể, bỏ mật khẩu và giữ nguyên `settings.jkr` trên máy đích. |
| ZIP chưa kiểm tra CRC, link bên trong archive và thư mục cha | Xác minh CRC và SHA-256, từ chối link, đường dẫn thoát, tên trùng và kích thước bất thường. |
| Recovery cũ thay cả nhóm save | Chuẩn bị trong thư mục riêng, giữ ZIP dự phòng, file gốc và danh sách đường dẫn. Hoàn tác các bước đã thực hiện nếu lỗi. |
| Cache chỉ được kiểm tra tồn tại, mod cài trực tiếp | Kiểm tra gói theo SHA-256 upstream khi có, CRC, cấu trúc và phiên bản. Chuẩn bị đủ các thành phần thiếu trước khi chuyển vào thư mục đích. |
| Bộ Steamodded mặc định chưa đối chiếu điểm vá | Chọn beta-1224a và Lovely v0.9.0. Báo xung đột khi thấy hai loader, mod trùng hoặc chữ ký patch không khớp. |
| Có thể nhận EXE ngoài thư viện Steam và gọi trực tiếp | Kiểm tra appmanifest theo App ID rồi yêu cầu Steam khởi chạy. |
| Tên backup dễ trùng | Thêm hậu tố nếu trùng, hiển thị dung lượng và SHA-256, giữ các ZIP cũ. |

### Kết quả kiểm thử

**22 nhóm kiểm tra PASS** trên Windows PowerShell **5.1.26100.10248**, dùng thư mục tạm và dữ liệu giả.

- Tìm thư viện Steam tùy chỉnh, đường dẫn Unicode và có khoảng trắng, EXE dán trong ngoặc kép, máy chưa cài game.
- Cài mod thiếu từ cache, bỏ qua bộ đã đủ, cài riêng một thành phần, từ chối cache sai digest, patch không tương thích và loader trùng.
- Backup lần đầu và lặp lại, tên trùng, từ chối đích trong cây save, ID động, bỏ mật khẩu.
- Restore mới và restore đè có kiểm soát, xác nhận phạm vi rộng, giữ mod và vanilla ngoài phạm vi, loại file cũ trong phạm vi, ZIP recovery và rollback sau khi chuyển một phần.
- Từ chối ZIP sai game, SHA-256, CRC, phiên bản v0.1, tên trùng, path traversal, symlink, ZIP cắt cụt và đích backup đi qua junction.
- Chặn khi có tiến trình Balatro giả, thử khóa giữa hai tiến trình PowerShell, mở menu Start với game giả và chạy entry point End để tạo ZIP đã xác minh.

### Hạn chế và nghiệm thu còn lại

- Môi trường phát triển từ chối truy cập GitHub trực tiếp qua PowerShell. Các ca cài đặt chạy với ZIP giả. Phiên bản, điểm vá và digest upstream được đối chiếu qua nguồn chính thức.
- Chưa thử game thật, RevoltG, khởi chạy Steam, Steam Cloud, quyền cài DLL, mở Explorer, thư mục save thực sinh hoặc chơi Archipelago với người khác. Dùng checklist trong README để phân biệt phục hồi ZIP và phục hồi từ server.
- Công cụ độc lập, đã đối chiếu luồng portable, khóa file và cách sao lưu của dự án tham khảo. [ArchiPlay-Lite](https://github.com/Newtz11/ArchiPlay-Lite)
