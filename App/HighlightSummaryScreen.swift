import SwiftUI
import UIKit

struct HighlightSummaryScreen: View {
    @ObservedObject var index: HighlightSummaryIndex
    @ObservedObject var thumbnails: DocumentThumbnailStore
    @ObservedObject private var localization = TayyaLocalization.shared
    let documentTitle: String
    let cardsURL: URL
    let jump: (UUID) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var renaming: HighlightRGB?
    @State private var colorName = ""
    @State private var draft: Flashcard?
    @State private var error: String?
    @State private var shared: URL?
    @State private var exporting = false
    @State private var exportGeneration = 0
    @State private var exportTask: Task<Void, Never>?
    @State private var pending: Calibration?
    private struct Calibration { var row: HighlightSummaryRow; var input: HighlightCalibrationInput; var request: Int }
    private struct ColorGroup: Identifiable {
        var color: HighlightRGB
        var rows: [HighlightSummaryRow]
        var id: String { color.key }
    }
    private var groups: [ColorGroup] {
        let grouped = Dictionary(grouping: index.rows, by: { $0.plan.color })
        return grouped.keys.sorted { $0.key < $1.key }.map { ColorGroup(color: $0, rows: grouped[$0] ?? []) }
    }
    private func name(_ color: HighlightRGB) -> String {
        index.colorNames.first { $0.color == color.key }?.name ?? "#" + color.key.uppercased()
    }
    var body: some View {
        NavigationStack {
            Group {
                if exporting { preparation }
                else {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: TayyaMetrics.inset) {
                            Text(TayyaLocalized("التظليلات") + ": \(index.rows.count)")
                                .font(.subheadline).foregroundStyle(TayyaTheme.detail)
                                .accessibilityIdentifier("highlightSummaryCount").accessibilityValue(String(index.rows.count))
                            if index.loading { ProgressView(TayyaLocalized("قراءة التظليلات الفعلية…")).accessibilityIdentifier("highlightSummaryLoading") }
                            if let error { Text(error).foregroundStyle(TayyaTheme.destructive).accessibilityIdentifier("highlightSummaryError") }
                            if !index.drawingFailures.isEmpty {
                                Label(TayyaLocalized("تعذّر قراءة بعض ملفات الرسم. التصدير متوقف حتى استعادة قراءتها."), systemImage: "exclamationmark.triangle")
                                    .foregroundStyle(TayyaTheme.destructive)
                            }
                            if index.sourceLinkWarning != nil {
                                Text(TayyaLocalized("روابط النص غير متاحة لبعض التظليلات. نستخدم المصدر البصري دون تغيير بياناته."))
                                    .font(.footnote).foregroundStyle(TayyaTheme.detail)
                            }
                            if index.catalogWarning != nil {
                                Text(TayyaLocalized("تعذّر قراءة أسماء الألوان. بقي الملف المحفوظ دون تغيير."))
                                    .font(.footnote).foregroundStyle(TayyaTheme.destructive)
                            }
                            if index.rows.isEmpty && !index.loading && index.drawingFailures.isEmpty {
                                VStack(spacing: 12) {
                                    Image(systemName: "highlighter").font(.largeTitle).foregroundStyle(TayyaTheme.brandInk)
                                    Text(TayyaLocalized("لا توجد تظليلات بعد")).font(.headline)
                                    Text(TayyaLocalized("استخدم قلم التظليل على المستند. الأقلام الملونة العادية لا تُضاف إلى هذا الملخص."))
                                        .foregroundStyle(TayyaTheme.detail)
                                }.frame(maxWidth: .infinity).padding(.vertical, 32)
                            }
                            ForEach(groups) { group in
                                HStack(spacing: 8) {
                                    Circle().fill(color(group.color)).frame(width: 14, height: 14).accessibilityHidden(true)
                                    Text(name(group.color)).font(.headline).lineLimit(2).accessibilityLabel(name(group.color))
                                    Spacer(minLength: 4)
                                    TayyaIconButton(title: "إعادة تسمية اللون", symbol: "pencil") {
                                        colorName = index.colorNames.first { $0.color == group.color.key }?.name ?? ""
                                        renaming = group.color
                                    }.accessibilityIdentifier("renameHighlightColor-" + group.color.key)
                                }
                                ForEach(group.rows) { row in
                                    HighlightSummaryCard(index: index, row: row,
                                        pageNumber: index.pageNumber(for: row.pageID),
                                        jump: { jump(row.pageID) }, card: { createCard(row) })
                                }
                            }
                        }.padding(TayyaMetrics.inset)
                    }.accessibilityIdentifier("highlightSummaryScreen")
                }
            }
            .background(TayyaTheme.paper)
            .navigationTitle(TayyaLocalized("ملخص التظليلات"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(TayyaLocalized("تم")) { cancelExport(); dismiss() }.accessibilityIdentifier("closeHighlightSummary")
                }
                ToolbarItemGroup(placement: .primaryAction) {
                    TayyaIconButton(title: "تصدير ملخص PDF", symbol: "square.and.arrow.up", action: beginExport)
                        .disabled(exporting || index.loading || index.rows.isEmpty || !index.drawingFailures.isEmpty)
                        .accessibilityIdentifier("exportHighlightSummary")
                    Menu {
                        Button(TayyaLocalized("إعادة بناء الملخص"), systemImage: "arrow.clockwise") { Task { await index.refresh(force: true) } }
                            .accessibilityIdentifier("rebuildHighlightSummary")
                    } label: { Image(systemName: "ellipsis").frame(width: 44, height: 44) }
                        .accessibilityLabel(TayyaLocalized("خيارات الملخص")).disabled(exporting || index.loading)
                }
            }
            .task(id: thumbnails.revision) { await index.refresh() }
            .onDisappear { cancelExport() }
            .alert(TayyaLocalized("اسم تصنيف اللون"), isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
                TextField(TayyaLocalized("الاسم"), text: $colorName)
                Button(TayyaLocalized("حفظ")) {
                    guard let renaming else { return }
                    do { try index.rename(renaming, to: colorName) } catch { self.error = error.localizedDescription }
                }.disabled(colorName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || colorName.count > 80)
                Button(TayyaLocalized("إلغاء"), role: .cancel) { }
            }
            .sheet(item: $draft) { card in
                CardEditor(card: card) { updated in
                    let store = FlashcardStore(url: cardsURL), saved = store.save(updated)
                    if let failure = store.error { error = failure }; return saved
                }.alert(TayyaLocalized("تعذّر إكمال العملية"), isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                    Button(TayyaLocalized("حسنًا"), role: .cancel) { error = nil }
                } message: { Text(error ?? "") }
            }
            .sheet(isPresented: Binding(get: { shared != nil }, set: { if !$0 { shared = nil } })) {
                if let shared { ShareDocument(url: shared, identifier: "highlightSummaryShareSheet") }
            }
        }
        .tint(TayyaTheme.brandInk).environment(\.layoutDirection, localization.direction).environment(\.locale, localization.locale)
    }
    private func color(_ rgb: HighlightRGB) -> Color {
        let value = UInt32(rgb.key, radix: 16) ?? 0
        return Color(red: Double((value >> 16) & 255) / 255, green: Double((value >> 8) & 255) / 255, blue: Double(value & 255) / 255)
    }
    private func createCard(_ row: HighlightSummaryRow) {
        guard let number = index.pageNumber(for: row.pageID) else { error = TayyaLocalized("صفحة المصدر غير متاحة."); return }
        error = nil
        draft = Flashcard(question: TayyaLocalized("ما الفكرة الأساسية؟"), answer: row.plan.snippet ?? "", page: number)
    }
    private var preparation: some View {
        VStack(spacing: 16) {
            ProgressView(TayyaLocalized("تجهيز ملخص PDF…"))
            if let pending {
                Text(TayyaLocalized("تجهيز محاذاة المقتطف من المصدر الفعلي.")).font(.subheadline).foregroundStyle(TayyaTheme.detail)
                HighlightSourcePreview(source: pending.input.page, drawing: pending.input.drawing, identity: pending.row.plan.visualKey) { mapping in
                    guard exporting, pending.request == exportGeneration else { return }
                    exportTask = Task {
                        do {
                            try await index.installCalibration(mapping, pageID: pending.row.pageID, sourceDigest: pending.input.sourceDigest)
                            try Task.checkCancellation()
                            guard exporting, pending.request == exportGeneration else { return }
                            self.pending = nil; advanceExport(pending.request)
                        } catch { failExport(error, request: pending.request) }
                    }
                } failed: { failExport($0, request: pending.request) }
                    .frame(height: 240).clipShape(RoundedRectangle(cornerRadius: 12)).accessibilityHidden(true)
            }
            Button(TayyaLocalized("إلغاء"), role: .cancel, action: cancelExport)
                .frame(minWidth: 44, minHeight: 44).accessibilityIdentifier("cancelHighlightExport")
        }.frame(maxWidth: .infinity, maxHeight: .infinity).padding(TayyaMetrics.inset)
    }
    private func beginExport() { cancelExport(); exporting = true; advanceExport(exportGeneration) }
    private func advanceExport(_ request: Int) {
        guard exporting, request == exportGeneration else { return }
        error = nil
        exportTask = Task {
            do {
                guard index.drawingFailures.isEmpty else { throw HighlightSummaryIndex.Failure.staleSnapshot }
                if let row = index.rows.first(where: { $0.mapping == nil }) {
                    let input = try await index.calibrationInput(for: row)
                    try Task.checkCancellation()
                    guard exporting, request == exportGeneration else { return }
                    pending = Calibration(row: row, input: input, request: request)
                    return
                }
                let snapshot = groups.flatMap(\.rows)
                let items = try snapshot.map { row -> HighlightSummaryPDF.Item in
                    guard let number = index.pageNumber(for: row.pageID) else { throw HighlightSummaryIndex.Failure.unavailablePage }
                    return HighlightSummaryPDF.Item(id: row.id, color: row.plan.color, colorName: name(row.plan.color), pageNumber: number, snippet: row.plan.snippet)
                }
                let rows = Dictionary(uniqueKeysWithValues: snapshot.map { ($0.id, $0) })
                let destination = FileManager.default.temporaryDirectory.appendingPathComponent("Tayya-Highlights-" + UUID().uuidString + ".pdf")
                let result = try await HighlightSummaryPDF.write(items: items, title: TayyaLocalized("ملخص التظليلات"), documentTitle: documentTitle,
                    pagePrefix: TayyaLocalized("صفحة"), rightToLeft: localization.language == .ar, destination: destination) { item in
                    guard let row = rows[item.id] else { throw HighlightSummaryIndex.Failure.staleSnapshot }
                    return try await index.image(for: row)
                }
                guard !Task.isCancelled, exporting, request == exportGeneration else { try? FileManager.default.removeItem(at: result); return }
                pending = nil; exporting = false; shared = result
            } catch { failExport(error, request: request) }
        }
    }
    private func cancelExport() { exportGeneration += 1; exportTask?.cancel(); exportTask = nil; pending = nil; exporting = false }
    private func failExport(_ failure: Error, request: Int) {
        guard request == exportGeneration else { return }
        if !(failure is CancellationError) { error = TayyaLocalized("تعذّر تجهيز الملخص.") + " " + failure.localizedDescription }
        pending = nil; exporting = false
    }
}

private struct HighlightSummaryCard: View {
    @ObservedObject var index: HighlightSummaryIndex
    let row: HighlightSummaryRow
    let pageNumber: Int?
    let jump: () -> Void
    let card: () -> Void
    @State private var image: UIImage?
    @State private var input: HighlightCalibrationInput?
    @State private var error: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(pageNumber.map { TayyaLocalized("صفحة") + " \($0)" } ?? TayyaLocalized("صفحة المصدر غير متاحة."))
                .font(.subheadline).foregroundStyle(TayyaTheme.detail)
            if let snippet = row.plan.snippet { Text(snippet).lineLimit(3).accessibilityLabel(snippet) }
            else { Text(TayyaLocalized("مقتطف بصري من المصدر")).font(.footnote).foregroundStyle(TayyaTheme.detail) }
            if let image {
                Image(uiImage: image).resizable().scaledToFit().frame(maxWidth: .infinity, maxHeight: 240)
                    .accessibilityLabel(TayyaLocalized("مقتطف بصري من المصدر"))
                    .accessibilityIdentifier("highlightSourceExcerpt-" + row.id)
            } else if let input {
                HighlightSourcePreview(source: input.page, drawing: input.drawing, identity: row.plan.visualKey) { mapping in
                    Task {
                        do { try await index.installCalibration(mapping, pageID: row.pageID, sourceDigest: input.sourceDigest) }
                        catch { self.error = error.localizedDescription }
                    }
                } failed: { error = $0.localizedDescription }
                    .frame(height: 200).clipShape(RoundedRectangle(cornerRadius: 12)).accessibilityHidden(true)
            } else { ProgressView().frame(maxWidth: .infinity, minHeight: 60) }
            if let error { Text(error).font(.footnote).foregroundStyle(TayyaTheme.destructive) }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { actions }.fixedSize(horizontal: true, vertical: false)
                VStack(alignment: .leading, spacing: 8) { actions }
            }
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
        .background(TayyaTheme.surface, in: RoundedRectangle(cornerRadius: 14))
        .task(id: row.plan.visualKey) {
            image = nil; input = nil; error = nil
            do { try await load() }
            catch is CancellationError { }
            catch {
                if error as? HighlightSummaryIndex.Failure == .staleSnapshot {
                    await index.refresh()
                    do { try Task.checkCancellation(); try await load() } catch is CancellationError { } catch { self.error = error.localizedDescription }
                } else { self.error = error.localizedDescription }
            }
        }
    }
    @ViewBuilder private var actions: some View {
        Button(action: jump) { Label(TayyaLocalized("انتقل للصفحة"), systemImage: "arrow.up.forward").frame(minHeight: 44) }
            .buttonStyle(.borderedProminent).disabled(pageNumber == nil)
            .accessibilityIdentifier("jumpToHighlight-" + row.id)
        Button(action: card) { Label(TayyaLocalized("إنشاء بطاقة"), systemImage: "rectangle.badge.plus").frame(minHeight: 44) }
            .buttonStyle(.bordered).disabled(pageNumber == nil)
            .accessibilityIdentifier("createHighlightCard-" + row.id)
    }
    private func load() async throws {
        if row.mapping == nil {
            let value = try await index.calibrationInput(for: row); try Task.checkCancellation(); input = value
        } else {
            let value = try await index.image(for: row); try Task.checkCancellation(); image = value
        }
    }
}
