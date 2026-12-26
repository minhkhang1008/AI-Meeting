# AI Meeting cho Mac

Dùng macOS 14.4 trở lên trên máy Apple Silicon. Tải [bản macOS](https://github.com/minhkhang1008/AI-Meeting/releases/download/v0.2.0-beta.1/AI-Meeting-macOS-arm64.zip), giải nén và kéo AI Meeting.app vào Applications. Bản thử nghiệm chỉ ký cục bộ và chưa được Apple công chứng.

1. Mở app trước khi vào họp. Trong Cài đặt, nhập tên, các cách đọc và từ khóa cần báo.
2. Cấp quyền thu âm hệ thống khi được hỏi. Chỉ cần quyền Trợ năng nếu dùng điều khiển chat Zoom.
3. Tắt AI nếu chỉ cần bản ghi tại máy. Nếu muốn ghi chú bằng AI, cài Codex CLI và chạy `codex login`, hoặc cấu hình API bên dưới. Chọn model có trên tài khoản của bạn.
4. Dùng Chạy thử trước buổi họp. Khi có bản ghi, bấm Xuất và chọn loại nội dung. Muốn xuất bản ghi cũ, chọn Buổi họp khác và chỉ đến thư mục đã lưu.

## Dùng API thay cho Codex

Trong **Cài đặt > AI**, chọn **API tương thích OpenAI**, điền Base URL (ví dụ `http://127.0.0.1:8080/v1`), API key nếu cần và tên model, rồi bấm **Kiểm tra kết nối**. Khi đó mọi việc dùng model này, và những chỗ bên dưới ghi "Codex" là nói về model đó.

- Server cần có `/chat/completions`. Nếu server không nhận `response_format`, ứng dụng tự gửi lại không kèm tham số này.
- Ô **Tham số thêm (JSON)** được ghép vào mọi yêu cầu, ví dụ để tắt chế độ suy nghĩ nếu server của bạn hỗ trợ.
- Địa chỉ `http://` chỉ dùng được với máy này hoặc mạng nội bộ; server ở xa cần `https://`.
- API key nằm trong `config.json`.

## Cách hoạt động

1. Khi Zoom phát tiếng khoảng 6 giây, ứng dụng tự bắt đầu theo dõi và tắt tiếng riêng Zoom. Ứng dụng khác vẫn nghe bình thường. Đừng tắt loa trong Zoom, vì khi đó không còn gì để nghe.
2. Gipformer, model chuyên tiếng Việt, chuyển lời nói thành chữ ngay trên máy. Âm thanh không được lưu và không rời máy; khi bật AI, phần chữ liên quan được gửi tới dịch vụ bạn chọn.
3. Nghe thấy tên, đội, nhóm hoặc dự án của bạn là báo ngay. Nếu cách nói rõ ràng là gọi bạn ("Khang ơi", "mời Khang"), tiếng Zoom cũng được mở ngay; nếu không, chờ Codex xác nhận mới mở. Chỉ những từ nghe na ná tên mới phải qua Codex trước khi báo.
4. Các điều cần báo trong phần cài đặt được báo ngay khi nghe đúng cụm từ. Codex cũng đọc các câu mới, mặc định cách nhau ít nhất 8 giây, để tìm câu cùng ý.
5. Khi Zoom ngừng phát tiếng 90 giây, hoặc đóng hẳn, ứng dụng tự viết bản tóm tắt.

Mỗi buổi họp có một thư mục trong `~/AI Meeting Notes`: `transcript.md`, `notes.md`, `calls.md` (những lần gọi tên), `alerts.md` (các điều cần báo), `summary.md`.

## Tự vào họp đúng giờ

Trong tab **Lịch họp**, dán link Zoom hoặc cả thư mời, chọn giờ và ngày lặp lại. Đến giờ, ứng dụng mở link bằng trình duyệt rồi theo dõi ngay. Nếu sau 20 giây trình duyệt chưa chuyển sang Zoom, ứng dụng mở thẳng Zoom.

- Lần đầu trình duyệt hỏi có mở Zoom không, hãy chọn luôn cho phép để sau này không phải bấm.
- Trong cài đặt Zoom, hãy bật: tự nối âm thanh máy tính, tắt micrô khi vào họp, tắt video khi vào họp.
- Máy phải mở và AI Meeting phải đang chạy. Ứng dụng giữ máy không tự ngủ trong 2 giờ trước giờ họp, nhưng gập máy thì máy vẫn ngủ. Nếu máy thức lại trong vòng 20 phút sau giờ bắt đầu, ứng dụng vẫn vào.
- Nếu cuộc họp trước chưa xong, ứng dụng báo và chờ, tối đa 20 phút.
- Link cá nhân dạng `zoom.us/my/...` không dùng được, vì không có số ID.
- Mật mã họp được lưu trong `config.json`, chỉ tài khoản của bạn trên máy đọc được.

## Báo thức và tự trả lời khi bạn không phản hồi

1. Có người gọi bạn mà bạn không chạm bàn phím hay chuột trong 10 giây: báo thức reo to ở loa máy. Âm lượng trở về như cũ khi chuông tắt.
2. Thêm 15 giây nữa vẫn không phản hồi: báo thức reo tiếp, đồng thời một câu ngắn được gửi vào chat riêng của người bạn chọn. Phần gửi tin chỉ chạy khi đã bật ở cửa sổ chính và điền tên người nhận đúng như trong Zoom.

Codex chỉ được nói điều có trong cuộc họp. Nếu câu trả lời quá dài, có cụm từ bị cấm (như "có mặt", "đã nộp") hoặc Codex lỗi, ứng dụng gửi câu an toàn thay thế.

- Tab **Thử trả lời** cho Codex trả lời các tình huống trong lớp học mà không gửi đi, để bạn chấm. Câu bạn sửa có thể dùng làm mẫu. Mẫu có cụm từ bị cấm không được tự gửi, mà dùng cho các nút gửi ở cửa sổ cảnh báo: bấm một lần là tắt báo thức và gửi câu trả lời như đang ngồi trong lớp, ví dụ "Dạ em có mặt ạ".
- Nút **Diễn tập ngủ quên** chạy cả quy trình với giọng máy, có báo thức thật nhưng không gửi tin.
- Nếu micrô trong Zoom đang mở, cả lớp có thể nghe thấy báo thức.

- Cần quyền Trợ năng, vì ứng dụng phải thao tác trên cửa sổ Zoom. Có thể phải cấp lại sau mỗi lần cài lại.
- Máy không được khóa màn hình, và chủ phòng phải cho phép chat riêng.
- Ứng dụng chỉ gửi khi Zoom đang hiện đúng tên người nhận. Nếu không chắc, nó không gửi và báo chuông lần nữa.
- Luôn dùng nút **Gửi thử** đầu buổi họp. Nếu lỗi, `~/Library/Application Support/AI Meeting/zoom-chat-layout.txt` cho biết Zoom đang hiện gì.

## Tùy chỉnh

Mọi thời gian chờ, chuông, model, chỉ dẫn cho Codex và từ dùng để nhận ra lời gọi đều chỉnh được trong **Cài đặt**. Khi chưa chỉnh một chỉ dẫn, ứng dụng dùng bản mặc định. Riêng quy tắc không làm theo mệnh lệnh nói trong cuộc họp thì cố định, để người khác không điều khiển được Codex bằng lời nói.

Từng tính năng AI (**Trả lời khi có người gọi**, **Canh các điều cần báo**, **Hỏi AI**, **Ghi chú trong lúc họp**, **Tóm tắt sau buổi họp**) có thể bật hoặc tắt độc lập trong **Cài đặt > AI**, nút **AI** ở cửa sổ chính hoặc trên thanh menu. Khi tắt hết AI, ứng dụng vẫn nhận giọng nói thành chữ trên máy, báo gọi tên trực tiếp và khớp từ khóa.

## Giới hạn

- Bản ghi không có dấu câu, và thuật ngữ tiếng Anh hay bị viết sai. Codex đoán lại theo ngữ cảnh khi viết ghi chú.
- Model Gipformer theo giấy phép CC BY-NC 4.0, chỉ dùng cho mục đích phi thương mại.
- Bản ghi không cho biết ai đang nói, và không có lời bạn nói qua mic.
- Vài giây đầu có thể bị mất khi ứng dụng tự bắt đầu theo tiếng Zoom hoặc khi Zoom phát tiếng ngay lúc vào.
- Nếu bạn chia sẻ toàn màn hình, người khác có thể thấy cửa sổ cảnh báo.
