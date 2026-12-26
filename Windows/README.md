# AI Meeting cho Windows 11 x64 · Bản thử nghiệm

1. Giải nén toàn bộ ZIP vào thư mục riêng, ví dụ C:\AI-Meeting. Mở AIMeeting.exe ngay trong thư mục đã giải nén. Giữ các DLL và thư mục model bên cạnh file exe. Bản này chưa ký số và đã kèm .NET.
2. Vào Cài đặt, nhập tên, nhóm và từ khóa, ngăn cách bằng dấu phẩy. Lưu cài đặt. AI mặc định tắt.
3. Khi được phép ghi lại nội dung cuộc họp, vào Zoom trên ứng dụng máy tính, kết nối âm thanh và bấm Bắt đầu nghe. Có thể bấm trước khi vào Zoom. App tìm phiên phát đang hoạt động của Zoom.exe và nghe tiến trình đó cùng các tiến trình con. Không hỗ trợ Zoom trong trình duyệt. App không thu mic và không lưu âm thanh. Tắt tiếng riêng Zoom là tùy chọn.
4. Nhờ một người trong cuộc họp thử nói tên bạn. Kiểm tra bản ghi và cửa sổ cảnh báo. App khớp cả cụm từ, bỏ qua dấu tiếng Việt nên có thể báo nhầm. Bấm Đã xem để ngừng chuông. Nếu bật lặp âm báo, sau 10 giây chuông hệ thống sẽ lặp mỗi 3 giây. Kiểm tra âm lượng âm thanh hệ thống trước khi dùng.
5. Bấm Dừng rồi Mở ghi chú. Dữ liệu nằm trong %USERPROFILE%\AI Meeting Notes theo từng buổi. Chỉ tạo thư mục khi có lời thoại. App dừng nếu tiến trình Zoom thoát hoặc không có tiếng khoảng 90 giây. Bấm Bắt đầu nghe lại nếu cần.

## Xuất ghi chú và bản ghi trên Mac và Windows

Bấm **Xuất** ở đầu khung bản ghi trên Mac hoặc trong tab **Cuộc họp** trên Windows. Chọn **Ghi chú**, **Bản ghi lời nói**, **Tóm tắt** hoặc **Gộp các phần đã có**, rồi chọn nơi lưu tệp Markdown (.md) mã hóa UTF-8. Trong lúc họp, bản xuất chỉ chứa nội dung đã lưu đến lúc bấm xuất. Bản gộp bỏ qua các phần chưa có và không chứa lịch sử hỏi đáp hay nhật ký cảnh báo.

Để xuất buổi trước, chọn **Xuất → Buổi họp khác**, chọn loại nội dung rồi chọn thư mục của buổi họp. Nếu AI tắt, vẫn xuất được bản ghi lời nói sau khi nhận dạng được câu đầu tiên.

## AI và quyền riêng tư

Bật AI khi đồng ý gửi văn bản đến dịch vụ bạn chọn.

- Với Codex, cài Codex CLI có trong PATH, chạy `codex login` rồi mở lại AI Meeting. Trong Cài đặt, bật cả AI và Dùng Codex CLI. Có thể bỏ trống Model Codex. App chạy `codex exec` trong thư mục tạm với quyền chỉ đọc, truyền nội dung qua stdin và xóa tệp trả lời sau khi đọc. Cần phiên bản CLI hỗ trợ các tùy chọn như --ephemeral và --ignore-user-config. Phiên bản được thử trên Mac là 0.180.0. Không cần điền API key.
- Với API, bỏ chọn Codex và điền Base URL dạng https://server/v1 hoặc http://127.0.0.1:8080/v1, tên model và API key nếu cần. API cần hỗ trợ POST /chat/completions. Key chỉ giữ trong bộ nhớ khi app chạy. Các cài đặt còn lại lưu ở %LOCALAPPDATA%\AI Meeting\config.json. Không đặt khóa trong URL.

Khi có lời thoại, app cập nhật notes.md khoảng 3 phút một lần và tổng kết vào summary.md lúc dừng. Hỏi AI gửi bản ghi lời nói kèm câu hỏi. Khi bạn đổi cài đặt kết nối AI, nút hỏi đáp tắt cho đến buổi tiếp theo. Bấm Hủy tác vụ AI trong lúc dừng nếu không muốn đợi API. Kiểm tra lại thông tin quan trọng với transcript.md. Các lần khớp tên và từ khóa được ghi vào calls.md và alerts.md. Các file văn bản không được mã hóa.

## Âm thanh Zoom

Bật Tắt tiếng riêng Zoom trong Cài đặt trước khi nghe. App tắt tiếng phiên phát Zoom đã chọn trong Windows, giữ nguyên mic và các ứng dụng khác. Khi nghe thấy tên hoặc nhóm, khi bấm Mở tiếng Zoom hoặc khi kết thúc nghe, app mở lại phiên mà nó đã tắt. Nếu 15 giây đầu không nhận được âm thanh, app cũng mở lại tiếng. App không tự mở tiếng nếu bạn đã tắt phiên đó từ trước. Nếu đóng app đột ngột, hãy kiểm tra bộ trộn âm lượng Windows.

## Trả lời riêng

1. Vào họp, bắt đầu nghe rồi mở khung chat trong cuộc họp Zoom. Chọn trước đúng người nhận riêng. Giữ khung chat hiện trên màn hình, ô nhập trống, máy không khóa. Đừng dùng khi có người trùng tên.
2. Trong tab Trả lời riêng, nhập đúng tên hiển thị và câu trả lời đã duyệt (tối đa 20 từ). Gửi thử có hộp xác nhận và sẽ gửi tin thật. Kiểm tra Zoom đã nhận tin trước khi bật tự gửi.
3. Bật tự gửi cho từng buổi. App chỉ lên lịch gửi khi nhận ra cách gọi trực tiếp như “Khang ơi” hoặc “mời Khang”. Nếu sau 25 giây không có thao tác chuột hay bàn phím, app thử gửi đúng câu đã duyệt. Đóng cảnh báo, đổi nội dung, tắt tự gửi hoặc dừng nghe để hủy. Hai lần thử tự động cách nhau ít nhất một phút.

App kiểm tra tên kèm nhãn riêng như “To: Khang (Privately)” trước khi nhập và trước khi bấm Gửi. Giao diện Zoom phải cung cấp nhãn này, ô nhập và nút Gửi qua Windows UI Automation. Nếu Zoom dùng bố cục khác hoặc bạn chuyển khung chat, app có thể không gửi. Kiểm tra tin nháp nếu gặp lỗi. App chỉ báo đã bấm Gửi, không xác nhận người kia đã nhận. AI không tự soạn hay thay đổi câu gửi đi.

## Lịch họp

Dán link dạng https://zoom.us/j/123456789 kèm mật mã nếu có. Chọn ngày bắt đầu, giờ theo máy và các thứ muốn lặp hằng tuần. Bỏ trống các thứ để mở một lần. Bấm Hẹn giờ để thêm từng lịch. Muốn sửa, chọn lịch, xóa và thêm lại.

Lịch được lưu tại %LOCALAPPDATA%\AI Meeting\calendar.dat bằng Windows DPAPI cho tài khoản hiện tại. Giữ app đang chạy và máy thức. Đến giờ, app mở link trong trình duyệt và bắt đầu chờ Zoom. Có thể phải xác nhận mở Zoom. Nếu đang nghe buổi khác hoặc app mở muộn, lịch được xử lý trong vòng 20 phút sau giờ hẹn.

## Giới hạn

Cần thử thu âm, chat và mở link trên Windows 11 với phiên bản Zoom bạn dùng trước khi dựa vào các tính năng này. Nếu không thấy chữ dù có người nói, hãy kiểm tra kết nối âm thanh Zoom, bỏ tùy chọn tắt tiếng rồi dừng và bắt đầu lại. Từ khóa được khớp theo cụm từ. Không dựa vào app làm kênh cảnh báo duy nhất.

## Thành phần

Model Gipformer 1.5 68M RNNT của G-Group AI Lab, giữ nguyên, chỉ dùng phi thương mại (CC BY-NC 4.0).
https://huggingface.co/g-group-ai-lab/gipformer1.5-68M-rnnt
https://creativecommons.org/licenses/by-nc/4.0/
Nhận dạng bằng sherpa-onnx (Apache 2.0), thu âm qua NAudio (MIT).
