# AI Meeting

Trợ lý cuộc họp Zoom dành cho người nói tiếng Việt. App chuyển lời nói thành chữ ngay trên máy, báo khi có người gọi tên và xuất ghi chú Markdown. Tắt AI nếu bạn chỉ cần bản ghi cục bộ và cảnh báo từ khóa.

**[Tải bản thử nghiệm v0.2.0-beta.1](https://github.com/minhkhang1008/AI-Meeting/releases/tag/v0.2.0-beta.1)** · [Thay đổi](CHANGELOG.md) · [Báo lỗi](https://github.com/minhkhang1008/AI-Meeting/issues/new/choose)

| Hệ điều hành | Bản tải kèm mô hình tiếng Việt | Hướng dẫn |
| --- | --- | --- |
| Windows 11 x64 | [Windows ZIP](https://github.com/minhkhang1008/AI-Meeting/releases/download/v0.2.0-beta.1/AI-Meeting-Windows-x64.zip) | [Cài đặt Windows](Windows/README.md) |
| macOS 14.4 trở lên, chip Apple Silicon | [macOS ZIP](https://github.com/minhkhang1008/AI-Meeting/releases/download/v0.2.0-beta.1/AI-Meeting-macOS-arm64.zip) | [Cài đặt macOS](docs/macOS.md) |

Tải gói ZIP đúng hệ điều hành ở bảng trên. Mục “Source code” do GitHub tạo tự động không phải là bộ cài. Có thể đối chiếu SHA-256 với [tệp kiểm tra](https://github.com/minhkhang1008/AI-Meeting/releases/download/v0.2.0-beta.1/SHA256SUMS.txt) bằng `Get-FileHash .\AI-Meeting-Windows-x64.zip` trong PowerShell hoặc `shasum -a 256 AI-Meeting-macOS-arm64.zip` trên Mac.

> Bản thử nghiệm chưa có chứng chỉ ký phát hành. Windows có thể hiện SmartScreen, macOS có thể chặn ứng dụng chưa được Apple xác minh. Chỉ mở khi bạn tin cậy nguồn tải. Chưa kiểm thử trực tiếp phần thu âm và điều khiển Zoom trên máy Windows thật.

## Dùng lần đầu

1. Giải nén toàn bộ gói. Trên Windows mở `AIMeeting.exe`. Trên Mac kéo `AI Meeting.app` vào Applications và mở app.
2. Nhập tên, tên nhóm và từ khóa như “điểm danh”, “hạn nộp”. Nếu chỉ cần bản ghi cục bộ, hãy tắt AI trước khi mở Zoom. Trên Mac, các tính năng AI mặc định bật.
3. Mở ứng dụng Zoom trên máy tính, kết nối âm thanh và thử trong một buổi họp được phép ghi lại. Windows cần bấm **Bắt đầu nghe**. Mac mặc định tự nghe khi Zoom phát tiếng.
4. Bấm **Xuất** để lưu bản ghi có thời gian, ghi chú, tóm tắt hoặc gộp các phần đã có vào một tệp Markdown. Chọn **Buổi họp khác** để xuất lại.

## Hai phiên bản có gì khác nhau?

| Tính năng | Windows | macOS |
| --- | --- | --- |
| Nhận dạng tiếng Việt tại máy | Có | Có |
| Ghi chú, hỏi đáp và tóm tắt | Codex CLI hoặc API | Codex CLI hoặc API |
| Báo khi có người gọi | Khớp tên và từ khóa | Thêm xác nhận ngữ cảnh bằng AI khi bật |
| Tắt tiếng riêng Zoom | Tùy chọn | Mặc định bật |
| Lịch họp | Một lần hoặc lặp theo thứ | Một lần hoặc lặp theo thứ |
| Trả lời riêng khi không phản hồi | Câu duyệt trước, cần mở sẵn chat riêng | Có thể dùng AI soạn câu trả lời |

Hãy thử cảnh báo và người nhận trước buổi họp. **Gửi thử** gửi tin nhắn thật. Không dùng tính năng gửi tự động khi có người trùng tên hoặc khi bạn chưa kiểm tra khung chat.

## Dữ liệu cuộc họp

Chỉ sử dụng khi có sự đồng ý cần thiết. Âm thanh được xử lý trên máy. App không lưu tệp âm thanh và không thu trực tiếp mic của bạn. Bản ghi và ghi chú lưu dạng văn bản trong thư mục `AI Meeting Notes` của tài khoản người dùng theo mặc định. Khi bật AI, phần chữ liên quan được gửi tới Codex hoặc máy chủ API bạn cấu hình. Xem [quyền riêng tư và cách báo lỗi](SECURITY.md).

App độc lập với Zoom và OpenAI. Mô hình [Gipformer 1.5](https://huggingface.co/g-group-ai-lab/gipformer1.5-68M-rnnt) của G-Group AI Lab được giữ nguyên theo [CC BY-NC 4.0](https://creativecommons.org/licenses/by-nc/4.0/). **Bản tải kèm mô hình chỉ dành cho mục đích phi thương mại.** Xem [thành phần bên thứ ba](THIRD_PARTY.md).

## Phát triển từ mã nguồn

[![Desktop checks](https://github.com/minhkhang1008/AI-Meeting/actions/workflows/check.yml/badge.svg)](https://github.com/minhkhang1008/AI-Meeting/actions/workflows/check.yml)

Mã nguồn được công khai để xem và kiểm tra. Dự án chưa công bố giấy phép riêng cho mã ứng dụng. Xem [thành phần bên thứ ba](THIRD_PARTY.md) để biết điều kiện sử dụng mô hình và thư viện.

Để tạo ZIP từ mã nguồn, cài .NET SDK 8 và Python 3.11+, chạy `python3 Windows/package.py` từ thư mục dự án. Script dùng lại model trên Mac hoặc tải theo danh sách SHA-256 trong `scripts/setup.sh`. Chạy `dotnet run --project Windows/Tests` để kiểm tra logic, thêm `-- <thư-mục-model>` để thử nhận dạng.

Dùng `./scripts/setup.sh --zip` để đóng gói bản Mac vào dist mà không cài đè ứng dụng.

## Cài đặt macOS

```sh
./scripts/setup.sh
```

Script kiểm tra Codex, tải model nhận giọng nói Gipformer 1.5 (270 MB) và thư viện sherpa-onnx (23 MB) nếu chưa có, rồi cài vào `~/Applications/AI Meeting.app`. Chạy lại sau mỗi lần sửa code. Vì ứng dụng không có chứng chỉ ký của Apple, macOS có thể hỏi lại quyền thu âm sau khi cài lại.

### Kiểm thử macOS

Chạy `scripts/setup.sh` ít nhất một lần trước, vì mã cần thư viện trong `vendor/`.

- `swift run core-tests`: kiểm tra bắt tên, cắt câu, link Zoom, lịch họp và cấu hình.
- `swift run aimeeting-sim --file talk.wav`: chạy toàn bộ quy trình với file WAV mono 16 kHz, có gọi AI thật (đặt `SIM_API_URL`, `SIM_API_MODEL`, `SIM_API_KEY` để thử API khác với cài đặt).
- `swift run aimeeting-sim --replies 2`: xem Codex sẽ gửi gì trong các tình huống lớp học, chạy 2 lượt.
- `swift run aimeeting-sim --transcribe talk.wav`: chỉ nhận giọng nói, chạy nhanh hết mức, để so chất lượng.
- `Sources/MeetingCore/Prompts.swift`: chỉ dẫn mặc định cho Codex.
- `swift scripts/make-icon.swift`: vẽ lại logo.
- `~/Library/Application Support/AI Meeting/config.json`: cài đặt đã lưu.

### Kiểm tra tích hợp Windows từ macOS

Cần .NET SDK 8, giọng Linh và ffmpeg. Đoạn thử dưới đây dùng Gipformer thật với máy chủ HTTP giả lập trên localhost, kiểm tra cả năm file Markdown. Phần này không chạy giao diện hoặc thu âm Zoom.

```sh
tmp=$(mktemp -d)
say -v Linh -o "$tmp/test.aiff" 'Khang ơi, hôm nay lớp mình điểm danh nhé'
ffmpeg -loglevel error -i "$tmp/test.aiff" -ar 16000 -ac 1 -f s16le "$tmp/test.pcm"
dotnet run --project Windows/Tests -- "$HOME/Library/Application Support/AI Meeting/models/gipformer1.5-68M-rnnt" "$tmp/test.pcm" --simulate
```
