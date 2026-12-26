# Thành phần đi kèm AI Meeting

Bản phát hành này dành cho mục đích phi thương mại. AI Meeting là dự án độc lập, không phải sản phẩm của Zoom, OpenAI hoặc G-Group AI Lab.

- Mô hình nhận dạng tiếng Việt [Gipformer 1.5 68M RNNT](https://huggingface.co/g-group-ai-lab/gipformer1.5-68M-rnnt) của G-Group AI Lab được phân phối nguyên trạng theo [CC BY-NC 4.0](https://creativecommons.org/licenses/by-nc/4.0/). Các tệp encoder.onnx, decoder.onnx, joiner.onnx và tokens.txt lấy từ [phiên bản c9afce3](https://huggingface.co/g-group-ai-lab/gipformer1.5-68M-rnnt/tree/c9afce3d7b1920daf60b32685e7aa3dca2c6fe52).
- [sherpa-onnx 2.0.4](https://github.com/k2-fsa/sherpa-onnx/tree/v2.0.4) của nhóm Next-gen Kaldi dùng giấy phép Apache 2.0. Bản macOS liên kết với các thư viện trong gói sherpa-onnx, gồm Kaldi, kaldifst, OpenFst, kaldi-native-fbank và Kiss FFT.
- [ONNX Runtime](https://github.com/microsoft/onnxruntime) của Microsoft dùng giấy phép MIT.
- Bản Windows dùng [NAudio 2.2.1](https://github.com/naudio/NAudio/tree/v2.2.1) của Mark Heath và [.NET 8](https://github.com/dotnet/runtime) của Microsoft và các cộng tác viên theo giấy phép MIT.

Giấy phép của các thành phần đi kèm chỉ áp dụng cho từng thành phần tương ứng. Zoom và Codex CLI được cài riêng.
