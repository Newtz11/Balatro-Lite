# Balatro Lite v0.2

Công cụ portable dành cho Balatro Archipelago trên Windows 10/11 x64 và Windows PowerShell 5.1. Cài Balatro bằng Steam, đăng nhập tài khoản sở hữu game và giải nén toàn bộ bản portable. Giữ các file BAT, PowerShell và thư mục `Packages` cùng nhau. Người chơi có thể vào Archipelago ngay, nơi Joker và Deck được mở theo item của phiên.

## Chơi và sao lưu

1. Mở **Start-Balatro.bat**. Công cụ tìm App ID 2379780 qua Steam appmanifest và thư viện. Nếu được hỏi, dán thư mục từ **Steam → Balatro → Manage → Browse local files**, hoặc kéo thả `Balatro.exe` vào console rồi nhấn Enter.
2. Nếu thiếu mod, Start dùng ZIP hợp lệ trong `Packages`. Khi được hỏi, nhập `D` để tải gói thiếu từ GitHub. Giữ thư mục `Packages` khi chuyển máy.
3. Chọn **1** để kéo thả hoặc dán ZIP, **2** để chơi với dữ liệu hiện có, **0** để thoát. Trước khi chọn **1**, tắt Steam Cloud riêng cho Balatro tại **Steam → Library → Balatro → Properties → General** nếu tùy chọn có mặt. Khi dữ liệu hiện có sẽ bị thay, công cụ liệt kê phạm vi và yêu cầu nhập `RESTORE`.
4. Chọn profile **Archipelago** ở góc dưới bên trái. Kết nối đúng room, seed và slot. Nhập lại mật khẩu nếu cần. Nếu Steam không mở game, kiểm tra đăng nhập và thử **Play** trong Steam. Nếu thiếu profile, kiểm tra trạng thái mod và log Lovely trong `%APPDATA%\Balatro\Mods\lovely`.
5. Cuối buổi, thoát hẳn Balatro rồi chạy **End-Balatro.bat**. Nhấn Enter để lưu vào Documents, hoặc dán thư mục đích đã tồn tại hay đường dẫn file ZIP mới. Tên mặc định là `Balatro_YYYY-MM-DD_HH-mm-ss.zip`, có hậu tố nếu trùng. Công cụ in đường dẫn, dung lượng, SHA-256 và mở Explorer.
6. Chép ZIP save và bộ portable kèm cache ra khỏi máy thuê trước khi kết thúc phiên.

## Bộ phiên bản dùng để nghiệm thu

| Thành phần | Phiên bản | Vị trí |
| --- | --- | --- |
| Balatro | Steam App ID 2379780, hướng tới **1.0.1o-FULL** | Thư mục do Steam quản lý |
| Lovely | **v0.9.0 Windows x64** | `version.dll` cạnh `Balatro.exe` |
| Steamodded | **1.0.0-beta-1224a**, commit `0540aa9d98b713bb334a8a5acfc0a6b1f459b318` | `%APPDATA%\Balatro\Mods\smods` |
| BalatroAP | **v0.1.9f**, asset `BalatroAP.zip` | `%APPDATA%\Balatro\Mods\BalatroAP`, có `lua-apclientpp\lua-apclientpp.dll` |

BalatroAP khai báo Steamodded từ beta-0614a và chỉ hỗ trợ Balatro Steam. Beta-1224a có điểm vá `convert_save_data()` và hai mẫu xử lý độ hiếm mà BalatroAP dùng. Steamodded 26.1002.0 đã đổi chữ ký hàm chuyển save. Lovely v0.9.0 dùng `version.dll`, còn v0.10.0 dùng `winmm.dll`. **Bộ này được đối chiếu ở mức mã nguồn. Việc nạp đồng thời ba mod trên build Steam 1.0.1o-FULL chưa được xác nhận trong game thật.** [Balatro trên Steam](https://store.steampowered.com/app/2379780/Balatro/) · [Header BalatroAP](https://github.com/BurndiL/BalatroAP/blob/v0.1.9f/randomizer.lua#L1-L18) · [Patch BalatroAP](https://github.com/BurndiL/BalatroAP/blob/v0.1.9f/lovely.toml) · [Steamodded beta-1224a](https://github.com/Steamodded/smods/releases/tag/1.0.0-beta-1224a) · [Lovely v0.9.0](https://github.com/ethangreen-dev/lovely-injector/tree/v0.9.0#manual-installation)

Để chuẩn bị cache offline, xem `Packages\README.txt`. Gói Lovely và BalatroAP được đối chiếu SHA-256 công bố trên GitHub. Với ZIP source của Steamodded, công cụ kiểm tra CRC, cấu trúc và `version.lua`. ZIP tải về được đưa vào cache sau kiểm tra. Nếu báo cache hỏng, di chuyển ZIP đó ra ngoài `Packages` và chạy lại. [SHA-256 Lovely](https://github.com/ethangreen-dev/lovely-injector/releases/expanded_assets/v0.9.0) · [SHA-256 BalatroAP](https://github.com/BurndiL/BalatroAP/releases/expanded_assets/v0.1.9f)

Nếu thấy hai loader, bản mod trùng hoặc patch không khớp, đóng game và di chuyển mục xung đột vào thư mục dự phòng ngoài game và `Mods`. Với mod có sẵn, nhận diện dựa trên file, cấu trúc và các điểm kiểm tra đã biết. Việc xác nhận một DLL có sẵn thực sự là Lovely và toàn bộ mod được nạp thuộc bước nghiệm thu. Máy thuê cần cho phép ghi thư mục game, save, cache và đích xuất ZIP bằng tài khoản hiện tại.

## Dữ liệu và phạm vi restore

Balatro lưu tại `%APPDATA%\Balatro`. BalatroAP cấp ID bằng `#G.PROFILES + 1`. `APSettings.json` lưu thông tin kết nối nhưng không ánh xạ ID. Khi chưa biết chắc ID AP, End sao lưu các tên file đã xác minh trong mọi profile số, nên ZIP có thể chứa vanilla. Restore chỉ thay nhóm dữ liệu được hỗ trợ trong các ID có mặt trong ZIP. Các ID ngoài phạm vi được giữ nguyên. Cùng ID số chưa đủ để xác định AP trên hai máy. [Mã tạo profile và lưu kết nối](https://github.com/BurndiL/BalatroAP/blob/v0.1.9f/randomizer.lua#L103-L154)

| Tệp | Vai trò và cách xử lý |
| --- | --- |
| `<id>\profile.jkr` | Tiến trình và thống kê local của profile |
| `<id>\save.jkr` | Snapshot local của run đang chơi |
| `<id>\meta.jkr` | Dữ liệu khám phá và mở khóa |
| `<id>\unlock_notify.jkr` | Thông báo mở khóa của profile |
| `<id>\*.jkr.bak` | Giữ bản phụ nếu tên gốc là một trong bốn mục trên |
| `APSettings.json` | Chỉ lưu `APAddress`, `APPort` và `APSlot`, nhập lại mật khẩu trong game |
| `settings.jkr` ở gốc | Thiết lập toàn game và lựa chọn local, giữ dữ liệu của máy đích |

ZIP chỉ gồm danh sách file save được phép. DLL, Mods, log, cache, file tạm và dữ liệu Steam để ngoài ZIP. Cài lại mod từ cache và đặt lại các tùy chọn Joker, Consumable và nội dung mod nếu đã đổi, vì Continue có kiểm tra chúng. [Các file AP xử lý khi nạp profile](https://github.com/BurndiL/BalatroAP/blob/v0.1.9f/randomizer.lua#L2302-L2324) · [Điều kiện Continue](https://github.com/BurndiL/BalatroAP/blob/v0.1.9f/ap_connection.lua#L1801-L1827)

Nếu đã xác định chắc ID AP trên máy nguồn, có thể tạo ZIP hẹp hơn. Ví dụ với ID 7, chạy `.\End-Balatro.bat -ProfileId 7` từ thư mục công cụ.

## Hoàn tác và ZIP cũ

ZIP v0.2 chứa manifest v2 và SHA-256 từng file. Công cụ kiểm tra CRC, kích thước tối đa 512 MiB sau giải nén, tối đa 2.048 file, tên trùng, đường dẫn và link. Restore kiểm tra dữ liệu đã giải nén trước khi thay. Chỉ mở ZIP có nguồn tin cậy.

Bản dự phòng nằm trong `%APPDATA%\Balatro-Lite-Recovery\<thời gian-mã>`. Restore lỗi giữa chừng sẽ cố hoàn tác và in vị trí recovery. Để hoàn tác một lần restore đã hoàn tất, đóng game và giữ Steam Cloud tắt. Di chuyển các file trong danh sách `incoming` của `restore-plan.json` vào thư mục dự phòng, rồi chép file từ `original` về đúng vị trí tương đối dưới `%APPDATA%\Balatro`. Nếu bị tắt máy giữa lúc chuyển file, giữ bản sao của cả cây save và recovery trước khi chỉnh. Dùng `previous`, `original` và `before-restore.zip` để xác định các file cũ cần trả lại. Có thể chọn `before-restore.zip` từ Start để phục hồi các file có trong ZIP đó. `original` có thể chứa mật khẩu cũ, hãy giữ riêng.

Menu từ chối ZIP **v0.1** vì phạm vi rộng và có thể chứa mật khẩu. Để chuyển đổi ZIP do chính bạn tạo, giải nén vào một thư mục riêng và đối chiếu SHA-256 theo manifest cũ. Dùng máy hoặc tài khoản Windows thử nghiệm, đóng game và chỉ chép các file profile đã xác định từ `data/<id>/` vào ID tương ứng. Nhập lại thông tin room và tạo ZIP mới bằng End. Nếu còn máy nguồn, tạo ZIP v0.2 trực tiếp ở đó.

## Nghiệm thu trên RevoltG

**Máy A.** Cài Balatro sạch bằng Steam, chạy Start, cài bộ mod cố định, chọn **2** và xác nhận mod đã nạp. Ghi lại phiên bản, room, seed, slot và tùy chọn BalatroAP. Thực hiện một check gửi item sang Minecraft hoặc game khác và nhận một item. Chơi dở một run, ghi lại ante, blind, Joker và các mở khóa. Thoát hẳn, chạy End rồi chép ZIP và cache về máy cá nhân.

**Máy B.** Cài cùng build Steam, chép bộ portable, cache và ZIP. Nếu có thể, chuẩn bị một profile vanilla ngoài phạm vi để đối chiếu. Tắt Steam Cloud riêng cho game, chạy Start và chọn **1**. Chọn Archipelago, nhập lại mật khẩu và kết nối đúng room, seed, slot cũ. Kiểm tra vanilla ngoài phạm vi, mở khóa, Continue và trạng thái run.

**Đối chứng server.** Trên phiên thuê sạch khác, dùng cùng bộ mod, chọn **2** và kết nối cùng room, seed, slot. So sánh trước khi chơi tiếp. BalatroAP có thể xóa các file local khi chọn AP và dựng lại run, deck wins và Joker wins từ dữ liệu server dùng khóa player/team. Nếu tiến trình có ở cả lượt dùng ZIP và lượt đối chứng, ghi nhận hiệu ứng server. Xác minh riêng dữ liệu ZIP bằng hash các file trước khi nạp AP. [Nạp profile](https://github.com/BurndiL/BalatroAP/blob/v0.1.9f/randomizer.lua#L2302-L2324) · [Đọc run từ server](https://github.com/BurndiL/BalatroAP/blob/v0.1.9f/ap_connection.lua#L1549-L1554) · [Các khóa lưu server](https://github.com/BurndiL/BalatroAP/blob/v0.1.9f/ap_connection.lua#L1837-L1858)

## Kiểm thử và SHA-256

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Tests\Test-Balatro-Lite.ps1
Get-FileHash .\Balatro-Lite-v0.2.zip -Algorithm SHA256
```

So sánh hash bản portable với `Balatro-Lite-v0.2.zip.sha256`. Xem [CHANGELOG](CHANGELOG.md) để biết kết quả đã chạy và giới hạn còn lại.
