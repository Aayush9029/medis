import SwiftUI
import UniformTypeIdentifiers

struct FilePathField: View {
    let title: String
    @Binding var path: String
    var prompt = "None"
    @State private var isChoosing = false

    var body: some View {
        LabeledContent(title) {
            HStack {
                Text(path.isEmpty ? prompt : (path as NSString).abbreviatingWithTildeInPath)
                    .foregroundStyle(path.isEmpty ? .tertiary : .secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                if !path.isEmpty {
                    Button("Clear", systemImage: "xmark.circle.fill") { path = "" }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                }
                Button("Choose…") { isChoosing = true }
            }
        }
        .fileImporter(isPresented: $isChoosing, allowedContentTypes: [.item]) { result in
            if case let .success(url) = result { path = url.path(percentEncoded: false) }
        }
        .fileDialogBrowserOptions(.includeHiddenFiles)
    }
}
