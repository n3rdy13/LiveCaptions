import SwiftUI

struct TranscriptsView: View {
    @EnvironmentObject private var store: TranscriptStore

    var body: some View {
        List {
            if store.files.isEmpty {
                Text("No transcripts yet. Each captioning session is saved here.")
                    .foregroundStyle(.secondary)
            }
            ForEach(store.files, id: \.self) { url in
                NavigationLink {
                    TranscriptDetailView(url: url)
                } label: {
                    Text(url.deletingPathExtension().lastPathComponent)
                }
            }
            .onDelete { offsets in
                offsets.map { store.files[$0] }.forEach(store.delete)
            }
        }
        .navigationTitle("Transcripts")
        .toolbar {
            if !store.files.isEmpty {
                ShareLink(items: store.files) {
                    Label("Export all", systemImage: "square.and.arrow.up")
                }
            }
        }
        .onAppear { store.refresh() }
    }
}

struct TranscriptDetailView: View {
    let url: URL
    @State private var text = ""

    var body: some View {
        ScrollView {
            Text(text)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
        }
        .navigationTitle(url.deletingPathExtension().lastPathComponent)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ShareLink(item: url)
        }
        .onAppear {
            text = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
        }
    }
}
