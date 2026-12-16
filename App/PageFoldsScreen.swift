import SwiftUI
import PDFKit

private extension PageFoldCategory {
    var tint: Color {
        switch self {
        case .important: return TayyaTheme.ink
        case .review: return .orange
        case .question: return .blue
        case .unclear: return TayyaTheme.destructive
        case .explanation: return .purple
        }
    }
}

struct PageFoldActions: View {
    @ObservedObject var workspace: PDFWorkspace
    var compact = false
    var body: some View {
        Menu {
            Button(TayyaLocalized("بدون تصنيف"), systemImage: "bookmark") { workspace.setPageFold(category: nil) }
            ForEach(PageFoldCategory.allCases) { category in
                Button(TayyaLocalized(category.title), systemImage: category.symbol) { workspace.setPageFold(category: category) }
                    .accessibilityIdentifier("pageFoldCategory-" + category.rawValue)
            }
            if workspace.currentFold != nil {
                Button(TayyaLocalized("إزالة الطيّة"), systemImage: "bookmark.slash", role: .destructive) { workspace.removePageFold() }
            }
        } label: {
            if compact {
                Image(systemName: workspace.currentFold == nil ? "bookmark" : "bookmark.fill")
                    .font(.system(size: TayyaMetrics.icon))
                    .frame(minWidth: 44, minHeight: 44)
            } else {
                Label(TayyaLocalized(workspace.currentFold?.category?.title ?? "طَيّة الصفحة"),
                      systemImage: workspace.currentFold == nil ? "bookmark" : "bookmark.fill")
            }
        } primaryAction: {
            if workspace.currentFold == nil { workspace.setPageFold(category: nil) }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(TayyaLocalized("طَيّة الصفحة"))
        .accessibilityHint(TayyaLocalized("اضغط مطولًا لتصنيف الطيّة أو إزالتها"))
        .accessibilityIdentifier("pageFoldMenu")
            .accessibilityValue(workspace.currentFold == nil ? TayyaLocalized("غير مطوية") : TayyaLocalized("مطوية"))
    }
}

private struct LibraryPageFold: Identifiable {
    var notebook: Notebook
    var fold: PageFold
    var page: Int?
    var id: String { notebook.id.uuidString + fold.id.uuidString }
}

struct PageFoldsScreen: View {
    @ObservedObject private var localization = TayyaLocalization.shared
    @ObservedObject var library: LibraryStore
    @Environment(\.dismiss) private var dismiss
    @State private var entries: [LibraryPageFold] = []
    @State private var book: UUID?
    @State private var category: PageFoldCategory?
    @State private var failure: String?
    @State private var loading = true

    private var filtered: [LibraryPageFold] {
        entries.filter { (book == nil || $0.notebook.id == book) && (category == nil || $0.fold.category == category) }
    }
    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker(TayyaLocalized("المستند"), selection: $book) {
                        Text(TayyaLocalized("كل الملفات")).tag(nil as UUID?)
                        ForEach(library.notebooks.filter { !$0.trashed }) { note in
                            Text(note.title).tag(Optional(note.id))
                        }
                    }
                    Picker(TayyaLocalized("التصنيف"), selection: $category) {
                        Text(TayyaLocalized("كل التصنيفات")).tag(nil as PageFoldCategory?)
                        ForEach(PageFoldCategory.allCases) { category in
                            Label(TayyaLocalized(category.title), systemImage: category.symbol).tag(Optional(category))
                        }
                    }
                }
                if loading { ProgressView() }
                if let failure { Text(failure).foregroundStyle(TayyaTheme.destructive) }
                if !loading && failure == nil && filtered.isEmpty {
                    Text(TayyaLocalized("اطوِ الصفحات المهمة من شريط المستند لتجدها هنا."))
                        .fixedSize(horizontal: false, vertical: true)
                }
                ForEach(filtered) { entry in
                    if let page = entry.page {
                        NavigationLink {
                            FoldDestination(note: entry.notebook, root: library.root, fold: entry.fold)
                        } label: { row(entry, page: page) }
                        .accessibilityIdentifier("pageFold-" + entry.fold.id.uuidString)
                    } else {
                        row(entry, page: nil)
                    }
                }
            }.navigationTitle(TayyaLocalized("طَيّاتي"))
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button(TayyaLocalized("تم")) { dismiss() } } }
                .task { await reload() }
        }.tint(TayyaTheme.ink)
            .environment(\.locale, localization.locale)
            .environment(\.layoutDirection, localization.direction)
    }
    private func row(_ entry: LibraryPageFold, page: Int?) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(entry.notebook.title).font(.headline).fixedSize(horizontal: false, vertical: true)
            Label {
                Text(TayyaLocalized(entry.fold.category?.title ?? "بدون تصنيف")).foregroundStyle(TayyaTheme.ink)
            } icon: {
                Image(systemName: entry.fold.category?.symbol ?? "bookmark")
                    .foregroundStyle(entry.fold.category?.tint ?? TayyaTheme.ink)
            }
            if let page { Text(String(format: TayyaLocalized("صفحة %d"), page)).font(.subheadline) }
            else { Text(TayyaLocalized("الصفحة محذوفة — الطيّة محفوظة للاستعادة")).foregroundStyle(TayyaTheme.detail) }
        }.frame(minHeight: 44).padding(.vertical, 4)
    }
    private func reload() async {
        loading = true
        let notes = library.notebooks.filter { !$0.trashed && $0.file.lowercased().hasSuffix(".pdf") }
        let root = library.root
        do {
            let result = try await Task.detached(priority: .userInitiated) {
                var entries: [LibraryPageFold] = []
                for note in notes {
                    try Task.checkCancellation()
                    let store = PageFoldStore(folder: root.appendingPathComponent(note.id.uuidString + "-audio/linked"))
                    let folds = try store.read()
                    guard !folds.isEmpty else { continue }
                    guard let document = PDFDocument(url: root.appendingPathComponent(note.file)) else { throw PageRemovalError.invalid }
                    for fold in folds {
                        entries.append(LibraryPageFold(notebook: note, fold: fold,
                                                       page: try store.pageNumber(for: fold, pageCount: document.pageCount)))
                    }
                }
                return entries
            }.value
            guard !Task.isCancelled else { return }
            entries = result; failure = nil; loading = false
        } catch { if !Task.isCancelled { failure = error.localizedDescription; loading = false } }
    }
}

/// Revalidate a source on arrival; stale library results never open another page.
private struct FoldDestination: View {
    let note: Notebook
    let root: URL
    let fold: PageFold
    @State private var page: Int?
    @State private var failure: String?
    var body: some View {
        Group {
            if let page { DocumentScreen(note: note, root: root, initialPage: page) }
            else if let failure { Text(failure).padding() }
            else { ProgressView() }
        }.task {
            do {
                let file = root.appendingPathComponent(note.file)
                guard let document = PDFDocument(url: file),
                      let target = try PageFoldStore(folder: root.appendingPathComponent(note.id.uuidString + "-audio/linked"))
                        .pageNumber(for: fold, pageCount: document.pageCount) else { throw PageRemovalError.invalid }
                page = target
            } catch { failure = error.localizedDescription }
        }
    }
}
