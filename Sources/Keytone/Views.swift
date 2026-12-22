import SwiftUI

extension Color {
    init(hex: String) {
        let v = UInt32(hex.trimmingCharacters(in: ["#"]), radix: 16) ?? 0x888888
        self.init(red: Double(v >> 16 & 255) / 255, green: Double(v >> 8 & 255) / 255, blue: Double(v & 255) / 255)
    }
}

/// Keyboard picture with the thin edge of the source image cropped off.
struct Preview: View {
    var id: String
    var body: some View {
        Image(nsImage: Catalog.preview(id)).resizable().scaledToFit().scaleEffect(1.03)
            .clipShape(.rect(cornerRadius: 8)).accessibilityHidden(true)
    }
}

struct AccessNotice: View {
    var model: Model
    var body: some View {
        if !model.granted {
            VStack(alignment: .leading, spacing: 8) {
                Text("Cần quyền Giám sát đầu vào").font(.headline)
                Text("Bật Keytone trong Cài đặt hệ thống › Quyền riêng tư & Bảo mật › Giám sát đầu vào (Input Monitoring). App chỉ đọc mã phím để phát tiếng, không lưu nội dung bạn gõ. Nếu vừa cập nhật app mà Keytone đã bật sẵn, hãy xoá nó bằng nút − rồi thêm lại.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                HStack {
                    Button(model.asked ? "Mở Cài đặt" : "Cấp quyền") { model.requestAccess() }
                        .buttonStyle(.borderedProminent)
                    if model.asked { Button("Đã bật, mở lại app") { model.relaunch() } }
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.orange.opacity(0.14), in: .rect(cornerRadius: 10))
        }
    }
}

struct BankPicker: View {
    var model: Model
    var body: some View {
        let banks = Catalog.shared.banks
        if model.board.banks.count > 1 {
            Picker("Switch", selection: Binding(get: { model.bank }, set: { model.select(model.board, bank: $0) })) {
                ForEach(model.board.banks, id: \.self) { Text(banks[$0]?.name ?? $0).tag($0) }
            }
            .labelsHidden().fixedSize()
        } else if let bank = banks[model.bank] {
            Label { Text(bank.name) } icon: {
                Circle().fill(Color(hex: bank.color)).frame(width: 8, height: 8)
            }
            .foregroundStyle(.secondary)
        }
    }
}

struct VolumeSlider: View {
    @Bindable var model: Model
    var body: some View {
        HStack {
            Image(systemName: model.volume == 0 ? "speaker.slash" : "speaker.wave.2").frame(width: 20)
            Slider(value: $model.volume, in: 0...1).accessibilityLabel("Âm lượng")
        }
    }
}

struct MenuPanel: View {
    @Bindable var model: Model
    var openLibrary: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Toggle(isOn: $model.enabled) { Text("Keytone").font(.headline).frame(maxWidth: .infinity, alignment: .leading) }
                .toggleStyle(.switch)
            AccessNotice(model: model)
            HStack(spacing: 12) {
                Preview(id: model.board.id).frame(width: 104)
                VStack(alignment: .leading, spacing: 4) {
                    Text(model.board.title).fontWeight(.medium).lineLimit(2)
                    BankPicker(model: model).font(.callout)
                }
            }
            VolumeSlider(model: model)
            Toggle("Tiếng khi nhả phím", isOn: $model.releases)
            Toggle("Tự chạy khi bật máy", isOn: Binding(get: { model.launchAtLogin }, set: { model.setLaunchAtLogin($0) }))
            if let error = model.loginError { Text(error).font(.caption).foregroundStyle(.red) }
            Divider()
            HStack {
                Button("Chọn bàn phím…", action: openLibrary)
                Spacer()
                Button("Thoát") { NSApp.terminate(nil) }
            }
        }
        .padding(14)
        .frame(width: 300)
    }
}

struct LibraryView: View {
    @Bindable var model: Model
    @State private var search = ""

    private var boards: [Board] {
        let q = search.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return Catalog.shared.boards }
        return Catalog.shared.boards.filter { b in
            ([b.title, b.color, b.size] + b.banks.flatMap { id in
                Catalog.shared.banks[id].map { [$0.name, $0.type] } ?? []
            }).contains { $0.localizedCaseInsensitiveContains(q) }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            header.padding(20)
            Divider()
            ScrollView {
                if boards.isEmpty {
                    ContentUnavailableView.search(text: search).padding(.top, 60)
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: 14)], spacing: 14) {
                    ForEach(boards) { board in card(board) }
                }
                .padding(20)
            }
        }
        .frame(minWidth: 640, minHeight: 520)
    }

    private var header: some View {
        VStack(spacing: 14) {
            AccessNotice(model: model)
            HStack(spacing: 24) {
                Preview(id: model.board.id).frame(width: 280, height: 148)
                VStack(alignment: .leading, spacing: 10) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(model.board.title).font(.title.weight(.semibold))
                        Text("\(model.board.color), \(model.board.size)").foregroundStyle(.secondary)
                    }
                    BankPicker(model: model)
                    VolumeSlider(model: model).frame(maxWidth: 240)
                    HStack {
                        Button { model.toggleDemo() } label: {
                            Label(model.demo ? "Dừng" : "Nghe thử", systemImage: model.demo ? "stop.fill" : "play.fill")
                        }
                        .controlSize(.large)
                        Toggle("Bật tiếng phím", isOn: $model.enabled).toggleStyle(.switch).padding(.leading, 8)
                    }
                }
                Spacer(minLength: 0)
            }
            TextField("Tìm theo hãng, tên hoặc switch", text: $search).textFieldStyle(.roundedBorder)
        }
    }

    private func card(_ board: Board) -> some View {
        let selected = board.id == model.board.id
        return Button { model.select(board) } label: {
            VStack(alignment: .leading, spacing: 6) {
                Preview(id: board.id).frame(maxWidth: .infinity)
                Text(board.title).fontWeight(.medium).lineLimit(1)
                Text(Catalog.shared.banks[board.banks[0]]?.name ?? "").font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            .padding(10)
            .background(.quaternary.opacity(selected ? 0.9 : 0.4), in: .rect(cornerRadius: 12))
            .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(selected ? Color.accentColor : .clear, lineWidth: 2) }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
