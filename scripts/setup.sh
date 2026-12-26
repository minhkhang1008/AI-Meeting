#!/bin/zsh
# Installs what the app needs, builds it and copies it to ~/Applications. Safe to run again after changes.
set -euo pipefail
cd "${0:A:h}/.."

# Codex is not needed when the app is set to use an API.
codex login status >/dev/null 2>&1 || echo "Lưu ý: chưa có Codex CLI đã đăng nhập. Hãy chạy 'codex login', hoặc chọn API trong Cài đặt > AI."

# fetch <sha256> <file> <url>: downloads only when the file is missing or damaged.
fetch() {
  echo "$1  $2" | shasum -a 256 -c --status 2>/dev/null && return
  mkdir -p "${2:h}"
  curl -fL --progress-bar -o "$2.part" "$3"
  echo "$1  $2.part" | shasum -a 256 -c --status || { echo "File tải về bị lỗi: ${2:t}"; exit 1; }
  mv "$2.part" "$2"
}

model="$HOME/Library/Application Support/AI Meeting/models/gipformer1.5-68M-rnnt"
source=https://huggingface.co/g-group-ai-lab/gipformer1.5-68M-rnnt/resolve/c9afce3d7b1920daf60b32685e7aa3dca2c6fe52
fetch 96b3c83c9c39afc4421f8fd2914d26b53ae837e56788a7bd5aece61580937c36 "$model/encoder.onnx" $source/encoder.onnx
fetch ea584ee86d6f74191f934f8b950013adcb2c33483785aa8b1b44fff3a7b30069 "$model/decoder.onnx" $source/decoder.onnx
fetch d146a1cff4a0060d7031e5eb91295773661bc52c356c952dd1e2759e60ffa94d "$model/joiner.onnx" $source/joiner.onnx
fetch f536d03c2e95ebd2930cf0abec88e823bd17d3c1933da7ae6a82db3b80605e15 "$model/tokens.txt" $source/tokens.txt

# sherpa-onnx runs the model inside the app. Only Apple silicon is set up here.
sherpa=sherpa-onnx-v2.0.4-osx-arm64-static-no-tts-lib
fetch c59422852f4af8d8efbc797785b9e0c0b09c973b2fc01020b375f33b08e71d2c "vendor/$sherpa.tar.bz2" \
  https://github.com/k2-fsa/sherpa-onnx/releases/download/v2.0.4/$sherpa.tar.bz2
rm -rf vendor/sherpa-onnx
mkdir -p vendor/sherpa-onnx
tar xjf "vendor/$sherpa.tar.bz2" -C vendor/sherpa-onnx --strip-components 2

swift build -c release --product AIMeeting
app="dist/AI Meeting.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources/models/gipformer1.5-68M-rnnt"
cp .build/release/AIMeeting "$app/Contents/MacOS/"
cp Resources/Info.plist "$app/Contents/"
cp Resources/AppIcon.icns "$app/Contents/Resources/"
cp "$model/encoder.onnx" "$model/decoder.onnx" "$model/joiner.onnx" "$model/tokens.txt" "$app/Contents/Resources/models/gipformer1.5-68M-rnnt/"
cp THIRD_PARTY.md "$app/Contents/Resources/"
cp -R Windows/Licenses "$app/Contents/Resources/"
strip -S "$app/Contents/MacOS/AIMeeting"
codesign --force --sign - "$app"
codesign --verify --deep --strict "$app"
if [[ "${1:-}" == "--zip" ]]; then
  ditto -c -k --norsrc --keepParent "$app" dist/AI-Meeting-macOS-arm64.zip
  exit 0
fi
mkdir -p ~/Applications
rm -rf ~/Applications/"AI Meeting.app"
cp -R "$app" ~/Applications/
echo "Đã cài vào ~/Applications/AI Meeting.app"

if [[ "${1:-}" == "--dmg" ]]; then
  staging="$(mktemp -d)"
  trap 'rm -rf "$staging"' EXIT
  cp -R "$app" "$staging/"
  ln -s /Applications "$staging/Applications"
  cat > "$staging/HUONG_DAN.txt" <<'EOF'
HƯỚNG DẪN CÀI ĐẶT AI MEETING (macOS Apple Silicon M1+, macOS 14.4+)

1. Kéo "AI Meeting.app" vào thư mục "Applications".
2. Lần đầu mở app, nếu macOS chặn (chưa xác minh):
   - Vào System Settings > Privacy & Security, kéo xuống bấm "Open Anyway".
   - Hoặc mở Terminal và chạy:
     xattr -cr "/Applications/AI Meeting.app"
3. Mở app > vào "Cài đặt":
   - Nhập tên của bạn (và các cách đọc na ná nếu có).
   - Tab AI: chọn "API tương thích OpenAI", điền Base URL, API key và tên model, rồi bấm "Kiểm tra kết nối".
4. Cấp quyền khi macOS hỏi:
   - Thu âm hệ thống (bắt buộc để nghe Zoom).
   - Trợ năng (chỉ cần nếu bật tự trả lời chat Zoom).
5. Trong Zoom: bật tự nối âm thanh máy tính, tắt mic/camera khi vào họp, và KHÔNG tắt loa trong Zoom.
EOF
  dmg="dist/AI-Meeting-arm64.dmg"
  rm -f "$dmg"
  hdiutil create -volname "AI Meeting" -srcfolder "$staging" -ov -format UDZO "$dmg"
  echo "Đã tạo gói cài đặt: $dmg"
fi
