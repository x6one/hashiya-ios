import SwiftUI

private func maskGradeTitle(_ grade: AnswerMaskGrade) -> String {
    switch grade {
    case .known: return TayyaLocalized("أعرفها")
    case .review: return TayyaLocalized("أحتاج مراجعة")
    case .unknown: return TayyaLocalized("ما عرفتها")
    }
}

struct AnswerMaskToolbar: View {
    @ObservedObject var workspace: PDFWorkspace
    @State private var results = false
    @State private var pendingSource: UUID?
    @State private var deleting: UUID?
    private var selected: UUID? { workspace.answerQuiz.selected }
    private var canGrade: Bool { selected.map { workspace.answerQuiz.revealed.contains($0) } ?? false }
    var body: some View {
        TayyaToolbar {
            TayyaIconButton(title: "إضافة قناع", symbol: "rectangle.badge.plus") { workspace.beginAnswerMaskCreation() }
                .accessibilityIdentifier("addAnswerMask")
                .accessibilityValue(TayyaLocalized(workspace.answerQuiz.mode == .create ? "ارسم مستطيلاً فوق الإجابة" : "إضافة قناع جديد"))
            TayyaIconButton(title: "إخفاء الإجابات", symbol: "eye.slash") { workspace.hideAnswerMasks() }
                .accessibilityIdentifier("hideAnswerMasks")
            Menu {
                Section(TayyaLocalized("قيّم الإجابة")) {
                    Button(maskGradeTitle(.known), systemImage: "checkmark.circle") { _ = workspace.gradeAnswerMask(.known) }
                        .disabled(!canGrade).accessibilityIdentifier("gradeAnswerMask-known")
                    Button(maskGradeTitle(.review), systemImage: "arrow.clockwise.circle") { _ = workspace.gradeAnswerMask(.review) }
                        .disabled(!canGrade).accessibilityIdentifier("gradeAnswerMask-review")
                    Button(maskGradeTitle(.unknown), systemImage: "xmark.circle") { _ = workspace.gradeAnswerMask(.unknown) }
                        .disabled(!canGrade).accessibilityIdentifier("gradeAnswerMask-unknown")
                }
                Section {
                    Button(TayyaLocalized("تعديل القناع"), systemImage: "rectangle.and.pencil.and.ellipsis") {
                        if let selected { _ = workspace.replaceAnswerMask(selected) }
                    }.accessibilityIdentifier("editAnswerMask")
                    Button(TayyaLocalized("تكرار القناع"), systemImage: "plus.square.on.square") {
                        if let selected { _ = workspace.duplicateAnswerMask(selected) }
                    }.accessibilityIdentifier("duplicateAnswerMask")
                    Button(TayyaLocalized("حذف القناع"), systemImage: "trash", role: .destructive) { deleting = selected }
                        .accessibilityIdentifier("deleteAnswerMask")
                }
            } label: { Image(systemName: "checkmark.bubble").font(.system(size: TayyaMetrics.icon)).frame(width: 44, height: 44) }
                .accessibilityLabel(TayyaLocalized("تقييم القناع وإجراءاته")).accessibilityIdentifier("answerMaskActions").disabled(selected == nil)
            Text("\(workspace.answerQuiz.masks.count)").font(.caption).monospacedDigit().frame(minWidth: 24)
                .accessibilityLabel(TayyaLocalized("أقنعة المستند")).accessibilityValue(String(workspace.answerQuiz.masks.count))
                .accessibilityIdentifier("answerMaskCount")
            TayyaIconButton(title: "نتائج الاختبار", symbol: "chart.bar.xaxis") { results = true }
                .accessibilityIdentifier("answerMaskResults")
            TayyaIconButton(title: "إنهاء الاختبار", symbol: "xmark") { workspace.endAnswerQuiz() }
                .accessibilityIdentifier("endAnswerQuiz")
        }
        .confirmationDialog(TayyaLocalized("حذف القناع؟"), isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })) {
            Button(TayyaLocalized("حذف القناع"), role: .destructive) {
                if let deleting { _ = workspace.removeAnswerMask(deleting) }; deleting = nil
            }.accessibilityIdentifier("confirmDeleteAnswerMask")
            Button(TayyaLocalized("إلغاء"), role: .cancel) { deleting = nil }
        } message: { Text(TayyaLocalized("يُحذف القناع ونتائجه فقط. يبقى المستند والرسم دون تغيير.")) }
        .sheet(isPresented: $results, onDismiss: {
            if let pendingSource { _ = workspace.openAnswerMaskSource(pendingSource); self.pendingSource = nil }
        }) {
            AnswerMaskResults(workspace: workspace) { pendingSource = $0; results = false }
        }
    }
}

private struct AnswerMaskResults: View {
    @ObservedObject var workspace: PDFWorkspace
    let open: (UUID) -> Void
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var localization = TayyaLocalization.shared
    @State private var pages: [UUID: Int] = [:]
    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text(TayyaLocalized("أقنعة للمراجعة فقط؛ لا تظهر في PDF المصدّر."))
                    Text(TayyaLocalized("يعرض السجل آخر 64 محاولة لكل قناع.")).font(.footnote).foregroundStyle(TayyaTheme.detail)
                }
                if workspace.answerQuiz.masks.isEmpty { Text(TayyaLocalized("أضف قناعاً فوق إجابة، ثم اكشفها وقيّمها.")) }
                ForEach(workspace.answerQuiz.masks) { mask in
                    Section {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(pages[mask.pageID].map { TayyaLocalized("صفحة") + " \($0)" } ?? TayyaLocalized("صفحة المصدر غير متاحة."))
                                .font(.headline)
                            ForEach(AnswerMaskGrade.allCases, id: \.rawValue) { grade in
                                Text(maskGradeTitle(grade) + ": \(mask.history.filter { $0.grade == grade }.count)")
                            }
                            Button(TayyaLocalized("انتقل للصفحة"), systemImage: "arrow.up.forward") { open(mask.id) }
                                .frame(minHeight: 44).disabled(pages[mask.pageID] == nil)
                                .accessibilityIdentifier("openAnswerMaskSource-" + mask.id.uuidString)
                        }.padding(.vertical, 8)
                        if !mask.history.isEmpty {
                            DisclosureGroup(TayyaLocalized("المحاولات الأخيرة")) {
                                ForEach(mask.history.reversed()) { event in
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(maskGradeTitle(event.grade))
                                        Text(event.at.formatted(.dateTime.year().month().day().hour().minute().locale(localization.locale)))
                                            .font(.caption).foregroundStyle(TayyaTheme.detail)
                                    }.padding(.vertical, 4)
                                }
                            }.accessibilityIdentifier("answerMaskHistory-" + mask.id.uuidString)
                        }
                    }
                }
            }
            .navigationTitle(TayyaLocalized("نتائج الاختبار"))
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(TayyaLocalized("تم")) { dismiss() }.accessibilityIdentifier("closeAnswerMaskResults") } }
            .task(id: ObjectIdentifier(workspace.document)) {
                if let ids = try? AudioPageIdentityStore(folder: workspace.audioFolder).identities(pageCount: workspace.document.pageCount) {
                    pages = Dictionary(uniqueKeysWithValues: ids.enumerated().map { ($0.element, $0.offset + 1) })
                } else { pages = [:] }
            }
        }.tint(TayyaTheme.brandInk).environment(\.layoutDirection, localization.direction).environment(\.locale, localization.locale)
    }
}
