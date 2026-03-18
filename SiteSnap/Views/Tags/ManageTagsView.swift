import SwiftUI
import SwiftData

struct ManageTagsView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \CustomTag.name) private var customTags: [CustomTag]

    @State private var showAddTag = false

    var body: some View {
        List {
            Section("Built-in Tags") {
                ForEach(PhotoTag.allCases, id: \.self) { tag in
                    HStack(spacing: 12) {
                        Image(systemName: tag.systemImage)
                            .foregroundStyle(builtInColor(tag))
                            .frame(width: 20)
                        Text(tag.rawValue)
                        Spacer()
                        Text("Built-in")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Section {
                ForEach(customTags) { tag in
                    HStack(spacing: 12) {
                        Circle()
                            .fill(tag.color)
                            .frame(width: 14, height: 14)
                        Text(tag.name)
                        Spacer()
                        Text("\(tag.photos.count) photos")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .onDelete { indexSet in
                    for i in indexSet { context.delete(customTags[i]) }
                    try? context.save()
                }

                Button {
                    showAddTag = true
                } label: {
                    Label("Add Custom Tag", systemImage: "plus.circle.fill")
                }
            } header: {
                Text("Custom Tags")
            } footer: {
                Text("Swipe left to delete a custom tag. Photos with that tag will become untagged.")
            }
        }
        .navigationTitle("Manage Tags")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showAddTag) {
            AddCustomTagSheet()
        }
    }

    private func builtInColor(_ tag: PhotoTag) -> Color {
        switch tag {
        case .before:    return .blue
        case .after:     return .green
        case .issue:     return .red
        case .completed: return .purple
        }
    }
}

// MARK: - Add Tag Sheet

struct AddCustomTagSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context

    @State private var name = ""
    @State private var selectedColor = "blue"

    private let columns = Array(repeating: GridItem(.flexible()), count: 5)

    var body: some View {
        NavigationStack {
            Form {
                Section("Tag Name") {
                    TextField("e.g. Electrical, Plumbing, HVAC", text: $name)
                        .autocorrectionDisabled()
                }
                Section("Color") {
                    LazyVGrid(columns: columns, spacing: 14) {
                        ForEach(CustomTag.colorOptions, id: \.name) { option in
                            Circle()
                                .fill(option.color)
                                .frame(width: 38, height: 38)
                                .overlay(
                                    Circle()
                                        .stroke(Color.primary.opacity(0.8), lineWidth: selectedColor == option.name ? 3 : 0)
                                        .padding(2)
                                )
                                .overlay(
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 14, weight: .bold))
                                        .foregroundStyle(.white)
                                        .opacity(selectedColor == option.name ? 1 : 0)
                                )
                                .onTapGesture { selectedColor = option.name }
                        }
                    }
                    .padding(.vertical, 8)
                }
            }
            .navigationTitle("New Tag")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Add") {
                        let tag = CustomTag(
                            name: name.trimmingCharacters(in: .whitespaces),
                            colorName: selectedColor
                        )
                        context.insert(tag)
                        try? context.save()
                        dismiss()
                    }
                    .bold()
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}
