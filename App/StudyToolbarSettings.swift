import SwiftUI

@MainActor final class StudyToolbarSettings: ObservableObject {
    static let shared = StudyToolbarSettings()
    @Published private(set) var layout = StudyToolbarLayout()
    @Published private(set) var error: String?
    private let store: StudyToolbarPreferences
    init(defaults: UserDefaults = .standard) {
        store = StudyToolbarPreferences(defaults: defaults)
        do { layout = try store.load() } catch { self.error = error.localizedDescription }
    }
    @discardableResult func update(_ value: StudyToolbarLayout) -> Bool {
        do { try store.save(value); layout = value; error = nil; return true }
        catch { self.error = error.localizedDescription; return false }
    }
}
extension StudyCoreTool {
    var title: String {
        switch self { case .pen: return "قلم"; case .text: return "نص"; case .selection: return "تحديد"; case .notes: return "الملاحظات"; case .pages: return "صفحات" }
    }
    var symbol: String {
        switch self { case .pen: return "pencil.tip"; case .text: return "textformat"; case .selection: return "lasso"; case .notes: return "note.text"; case .pages: return "square.grid.2x2" }
    }
}
struct StudyToolbarSettingsScreen: View {
    @ObservedObject var settings: StudyToolbarSettings
    @ObservedObject private var pens = PenPresetStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var groupName = ""
    @State private var editingGroup: UUID?
    @State private var namingGroup = false
    @State private var deletingGroup: UUID?
    @State private var groupError = false
    private func binding<Value>(_ key: WritableKeyPath<StudyToolbarLayout, Value>) -> Binding<Value> {
        Binding(get: { settings.layout[keyPath: key] }, set: { value in
            var updated = settings.layout; updated[keyPath: key] = value; settings.update(updated)
        })
    }
    var body: some View {
        NavigationStack {
            List {
                Section(TayyaLocalized("شريط أدوات الدراسة")) {
                    Picker(TayyaLocalized("موضع الشريط"), selection: binding(\.placement)) {
                        Text(TayyaLocalized("أعلى")).tag(StudyToolbarPlacement.top)
                        Text(TayyaLocalized("أسفل")).tag(StudyToolbarPlacement.bottom)
                    }.pickerStyle(.menu).accessibilityIdentifier("studyToolbarPlacement")
                    Toggle(TayyaLocalized("وضع أعسر"), isOn: binding(\.leftHanded)).accessibilityIdentifier("studyLeftHanded")
                    Text(TayyaLocalized("يعكس توزيع الأدوات دون تغيير اتجاه النص.")).font(.footnote).foregroundStyle(TayyaTheme.detail)
                    Toggle(TayyaLocalized("إخفاء الأدوات أثناء القراءة"), isOn: binding(\.hidesWhileReading))
                        .accessibilityIdentifier("studyHideWhileReading")
                }
                Section(TayyaLocalized("ترتيب الأدوات الأساسية")) {
                    ForEach(settings.layout.tools, id: \.self) { tool in
                        Label(TayyaLocalized(tool.title), systemImage: tool.symbol)
                            .accessibilityIdentifier("studyToolOrder-" + tool.rawValue)
                            .accessibilityAction(named: Text(TayyaLocalized("نقل لأعلى"))) { shift(tool, by: -1) }
                            .accessibilityAction(named: Text(TayyaLocalized("نقل لأسفل"))) { shift(tool, by: 1) }
                    }.onMove { offsets, destination in
                        var updated = settings.layout; updated.tools.move(fromOffsets: offsets, toOffset: destination); settings.update(updated)
                    }
                }
                Section(TayyaLocalized("مجموعات الأقلام حسب المادة")) {
                    groupRow(id: nil, name: TayyaLocalized("الافتراضية"))
                    ForEach(pens.groups) { group in
                        HStack {
                            groupRow(id: group.id, name: group.name)
                            Menu {
                                Button(TayyaLocalized("إعادة تسمية"), systemImage: "pencil") {
                                    editingGroup = group.id; groupName = group.name; namingGroup = true
                                }
                                Button(TayyaLocalized("حذف المجموعة"), systemImage: "trash", role: .destructive) { deletingGroup = group.id }
                            } label: { Image(systemName: "ellipsis").frame(width: 44, height: 44) }
                                .accessibilityLabel(TayyaLocalized("إجراءات المجموعة") + " " + group.name)
                        }
                    }
                    Button(TayyaLocalized("إضافة مجموعة أقلام"), systemImage: "plus") {
                        editingGroup = nil; groupName = ""; namingGroup = true
                    }.accessibilityIdentifier("addStudyPenGroup")
                    Text(TayyaLocalized("تبدأ المجموعة بنسخة من الأقلام الحالية. تبقى الأقلام الافتراضية القديمة محفوظة."))
                        .font(.footnote).foregroundStyle(TayyaTheme.detail)
                }
                if let error = settings.error ?? pens.error { Text(error).foregroundStyle(TayyaTheme.destructive).accessibilityIdentifier("studySettingsError") }
            }
            .navigationTitle(TayyaLocalized("أدوات الدراسة"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(TayyaLocalized("تم")) { dismiss() }.accessibilityIdentifier("closeStudySettings") }
                ToolbarItem(placement: .primaryAction) { EditButton().accessibilityIdentifier("editStudyToolOrder") }
            }
            .alert(TayyaLocalized("اسم مجموعة الأقلام"), isPresented: $namingGroup) {
                TextField(TayyaLocalized("اسم المادة"), text: $groupName).accessibilityIdentifier("studyPenGroupName")
                Button(TayyaLocalized("حفظ")) {
                    if let id = editingGroup { groupError = !pens.renameGroup(id, name: groupName) }
                    else { groupError = pens.addGroup(name: groupName) == nil }
                }
                Button(TayyaLocalized("إلغاء"), role: .cancel) { }
            }
            .alert(TayyaLocalized("تعذّر حفظ المجموعة"), isPresented: $groupError) {
                Button(TayyaLocalized("حسنًا"), role: .cancel) { }
            } message: { Text(TayyaLocalized("اختر اسمًا مختلفًا غير فارغ، حتى ٨٠ حرفًا. تبقى الإعدادات المحفوظة دون تغيير عند الخطأ.")) }
            .confirmationDialog(TayyaLocalized("حذف المجموعة؟ تبقى الأقلام الافتراضية محفوظة."), isPresented: Binding(get: { deletingGroup != nil }, set: { if !$0 { deletingGroup = nil } })) {
                Button(TayyaLocalized("حذف المجموعة"), role: .destructive) {
                    if let id = deletingGroup { groupError = !pens.removeGroup(id) }; deletingGroup = nil
                }
            }
        }
    }
    private func groupRow(id: UUID?, name: String) -> some View {
        Button { groupError = !pens.selectGroup(id) } label: {
            HStack {
                Text(name).foregroundStyle(TayyaTheme.ink)
                Spacer(minLength: 8)
                if pens.selectedGroupID == id { Image(systemName: "checkmark").foregroundStyle(TayyaTheme.ink) }
            }.frame(minHeight: 44).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityIdentifier("studyPenGroup-" + (id?.uuidString ?? "default"))
            .accessibilityAddTraits(pens.selectedGroupID == id ? .isSelected : [])
    }
    private func shift(_ tool: StudyCoreTool, by direction: Int) {
        guard let index = settings.layout.tools.firstIndex(of: tool), settings.layout.tools.indices.contains(index + direction) else { return }
        var updated = settings.layout; updated.tools.swapAt(index, index + direction); settings.update(updated)
    }
}

/// Both children stay at the same structural identity while only placement
/// changes. Reserve actual content bounds; a PDF overlay/GeometryReader must
/// not depend on a ScrollView interpreting a toolbar safe-area inset.
struct StudyEditorLayout: Layout {
    var placement: StudyToolbarPlacement
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard subviews.count == 2 else { return .zero }
        let width = proposal.width.flatMap { $0.isFinite ? max(0, $0) : nil }
            ?? subviews.map { $0.sizeThatFits(.unspecified).width }.max() ?? 0
        let toolbar = subviews[1].sizeThatFits(ProposedViewSize(width: width, height: nil))
        let height = proposal.height.flatMap { $0.isFinite ? max(0, $0) : nil }
            ?? subviews[0].sizeThatFits(ProposedViewSize(width: width, height: nil)).height + toolbar.height
        return CGSize(width: width, height: height)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count == 2 else { return }
        let height = subviews[1].sizeThatFits(ProposedViewSize(width: bounds.width, height: nil)).height
        let frames = StudyEditorFrames.calculate(in: bounds, toolbarHeight: height, placement: placement)
        subviews[0].place(at: frames.document.origin, anchor: .topLeading, proposal: ProposedViewSize(frames.document.size))
        subviews[1].place(at: frames.toolbar.origin, anchor: .topLeading, proposal: ProposedViewSize(frames.toolbar.size))
    }
}
