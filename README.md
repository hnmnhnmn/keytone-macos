# Keytone cho macOS

App menu bar (Swift, macOS 14+): gõ phím ở bất kỳ app nào cũng phát tiếng bàn phím cơ. 71 bàn phím, 76 bộ tiếng, lấy từ [1weiho/keytone](https://github.com/1weiho/keytone).

- `./build.sh`: build `Keytone.app` và tự kiểm tra (`--selftest`).
- `./build.sh --install`: build rồi chép vào `/Applications`.
- `Keytone.app/Contents/MacOS/Keytone --play`: phát thử vài phím qua loa.

## Quyền
Cần **Input Monitoring** (Giám sát đầu vào). App chỉ đọc mã phím, không lưu, không gửi mạng.
App ký ad-hoc nên sau mỗi lần build lại phải cấp quyền lại. Nếu đã bật mà không chạy:
`tccutil reset ListenEvent com.huy.keytone`, mở lại app rồi cấp quyền. Có chứng chỉ ký thì dùng `SIGN_ID="..." ./build.sh` để khỏi cấp lại.

## Mã nguồn (`Sources/Keytone`)
- `KeyMonitor.swift`: nghe phím toàn hệ thống; bỏ qua phím giữ lặp và phím giả do bộ gõ tiếng Việt tạo ra.
- `SoundEngine.swift`: phát mẫu (cao độ, âm lượng, trái/phải ngẫu nhiên nhẹ như bản web); nghỉ sau 30 giây không gõ.
- `KeyMap.swift`: mã phím macOS sang vị trí và loại phím. `Catalog.swift`: đọc `Resources/catalog.json`.
- `Model.swift`, `Views.swift`, `App.swift`: trạng thái và giao diện.

## Bản quyền
Repo gốc không có file license; tiếng và ảnh lấy từ nhiều nguồn (ghi trong `Resources/catalog.json`). Dùng cá nhân; kiểm tra quyền trước khi phát hành hoặc bán.
