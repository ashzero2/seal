import ShuinCore
import SwiftUI

/// Rename a tag and pick its icon; state lives in `AppModel.editingTag`.
struct TagEditSheet: View {
    @Environment(AppModel.self) private var model

    private let columns = [GridItem(.adaptive(minimum: 36, maximum: 36), spacing: Space.xs)]

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Text("Edit Tag").font(.headline)
            HStack(spacing: Space.s) {
                Image(systemName: model.editingTag?.icon?.symbol ?? "number")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 30, height: 30)
                    .background(Color.fieldFill, in: RoundedRectangle(cornerRadius: Radius.field))
                TextField(
                    "Tag name", text: Binding(get: { model.editingTag?.name ?? "" }, set: { model.editingTag?.name = $0 })
                )
                .textFieldStyle(.plain)
                .font(.system(size: 14))
                .padding(.horizontal, Space.s)
                .frame(height: 30)
                .background(Color.fieldFill, in: RoundedRectangle(cornerRadius: Radius.field))
                .onSubmit { if model.tagDraftNote?.blocksSave != true { model.saveTagEdit() } }
            }
            Text(model.tagDraftNote?.text ?? "Renaming changes the tag in every note, subtags included.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Text("Icon").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            ScrollView {
                LazyVGrid(columns: columns, spacing: Space.xs) {
                    iconCell(nil)
                    ForEach(TagIcons.all) { iconCell($0) }
                }
                .padding(2)
            }
            .frame(height: 196)

            HStack {
                Spacer()
                Button("Cancel") { model.editingTag = nil }
                    .keyboardShortcut(.cancelAction)
                Button("Save") { model.saveTagEdit() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(model.tagDraftNote?.blocksSave == true)
            }
        }
        .padding(Space.l + Space.xs)
        .frame(width: 380)
    }

    private func iconCell(_ icon: TagIcon?) -> some View {
        let selected = model.editingTag?.icon?.id == icon?.id
        return Button {
            model.editingTag?.pick(icon)
        } label: {
            Image(systemName: icon?.symbol ?? "number")
                .font(.system(size: 15))
                .foregroundStyle(selected ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
                .frame(width: 36, height: 32)
                .background(
                    selected ? Color.selectionFill : .clear, in: RoundedRectangle(cornerRadius: Radius.row)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(icon.map { $0.id.capitalized } ?? "Plain #")
        .accessibilityLabel(icon.map { $0.id.capitalized } ?? "Plain #")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
