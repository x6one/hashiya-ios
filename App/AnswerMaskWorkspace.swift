import Foundation

@MainActor struct AnswerMaskQuizState {
    var mode: AnswerMaskSurface.Mode = .inactive
    var masks: [AnswerMask] = []
    var session = AnswerMaskSession()
    var selected: UUID?
    var active: Bool { mode != .inactive }
    var revealed: Set<UUID> { Set(session.revealed.keys) }
}

extension PDFWorkspace {
    var answerMaskStore: AnswerMaskStore { AnswerMaskStore(folder: audioFolder) }
    func answerMaskCurrentPageID() throws -> UUID {
        guard page > 0, page <= document.pageCount,
              let ids = try AudioPageIdentityStore(folder: audioFolder).identities(pageCount: document.pageCount) else {
            throw AnswerMaskStore.Failure.invalid
        }
        return ids[page - 1]
    }
    func answerMaskPageNumber(_ mask: AnswerMask) -> Int? {
        guard let ids = try? AudioPageIdentityStore(folder: audioFolder).identities(pageCount: document.pageCount),
              let index = ids.firstIndex(of: mask.pageID) else { return nil }
        return index + 1
    }
    @discardableResult func beginAnswerQuiz() -> Bool {
        do {
            let masks = try answerMaskStore.read()
            // Existing primary masks cannot silently receive replacement UUIDs
            // if a damaged/restored folder has lost its original identity file.
            guard try AudioPageIdentityStore(folder: audioFolder).identities(pageCount: document.pageCount, create: masks.isEmpty) != nil else {
                throw AnswerMaskStore.Failure.invalid
            }
            var state = AnswerMaskQuizState(); state.masks = masks; state.mode = .study
            answerQuiz = state; return true
        } catch {
            self.error = TayyaLocalized("تعذّر قراءة أقنعة الاختبار. بقيت البيانات المحفوظة دون تغيير.")
            return false
        }
    }
    func endAnswerQuiz() { answerQuiz = AnswerMaskQuizState() }
    func beginAnswerMaskCreation() {
        guard answerQuiz.active else { return }
        var state = answerQuiz; state.session.close(); state.selected = nil; state.mode = .create; answerQuiz = state
    }
    func hideAnswerMasks() {
        guard answerQuiz.active else { return }
        var state = answerQuiz; state.session.close(); state.selected = nil; state.mode = .study; answerQuiz = state
    }
    @discardableResult func replaceAnswerMask(_ id: UUID) -> Bool {
        guard answerQuiz.active, let mask = answerQuiz.masks.first(where: { $0.id == id }),
              (try? answerMaskCurrentPageID()) == mask.pageID else { return false }
        var state = answerQuiz; state.session.close(); state.selected = id; state.mode = .replace(id); answerQuiz = state
        return true
    }
    @discardableResult func commitAnswerMask(_ region: AnswerMaskRegion, pageID: UUID, replacing id: UUID?) -> Bool {
        guard answerQuiz.active, (try? answerMaskCurrentPageID()) == pageID else { return false }
        do {
            let selected: UUID
            if let id {
                guard answerQuiz.mode == .replace(id), answerQuiz.masks.contains(where: { $0.id == id && $0.pageID == pageID }) else { return false }
                try answerMaskStore.move(id, to: region); selected = id
            } else {
                guard answerQuiz.mode == .create else { return false }
                selected = try answerMaskStore.add(pageID: pageID, region: region).id
            }
            var state = answerQuiz; state.masks = try answerMaskStore.read(); state.session.close()
            state.mode = .study; state.selected = selected; answerQuiz = state; return true
        } catch { answerMaskSaveFailed(); return false }
    }
    @discardableResult func activateAnswerMask(_ id: UUID) -> Bool {
        guard answerQuiz.mode == .study, let mask = answerQuiz.masks.first(where: { $0.id == id }),
              (try? answerMaskCurrentPageID()) == mask.pageID else { return false }
        var state = answerQuiz; _ = state.session.reveal(id); state.selected = id; answerQuiz = state; return true
    }
    @discardableResult func gradeAnswerMask(_ grade: AnswerMaskGrade, at date: Date = Date()) -> Bool {
        guard answerQuiz.mode == .study, let id = answerQuiz.selected,
              let mask = answerQuiz.masks.first(where: { $0.id == id }), answerQuiz.revealed.contains(id),
              (try? answerMaskCurrentPageID()) == mask.pageID else { return false }
        do {
            var state = answerQuiz
            try state.session.rate(id, grade: grade, at: date, store: answerMaskStore)
            state.masks = try answerMaskStore.read(); state.selected = nil; answerQuiz = state; return true
        } catch { answerMaskSaveFailed(); return false }
    }
    @discardableResult func duplicateAnswerMask(_ id: UUID) -> Bool {
        guard answerQuiz.active, let mask = answerQuiz.masks.first(where: { $0.id == id }),
              (try? answerMaskCurrentPageID()) == mask.pageID else { return false }
        do {
            var region = mask.region
            region.x = min(1 - region.width, region.x + 0.03); region.y = min(1 - region.height, region.y + 0.03)
            let copy = try answerMaskStore.duplicate(id, at: region)
            var state = answerQuiz; state.masks = try answerMaskStore.read(); state.session.close()
            state.mode = .study; state.selected = copy.id; answerQuiz = state; return true
        } catch { answerMaskSaveFailed(); return false }
    }
    @discardableResult func removeAnswerMask(_ id: UUID) -> Bool {
        guard answerQuiz.active else { return false }
        do {
            try answerMaskStore.remove(id)
            var state = answerQuiz; state.masks = try answerMaskStore.read(); state.session.close()
            state.mode = .study; state.selected = nil; answerQuiz = state; return true
        } catch { answerMaskSaveFailed(); return false }
    }
    func answerQuizPageChanged() {
        guard answerQuiz.active else { return }
        var state = answerQuiz; state.session.close(); state.selected = nil
        if case .replace = state.mode { state.mode = .study }
        answerQuiz = state
    }
    @discardableResult func openAnswerMaskSource(_ id: UUID) -> Bool {
        guard answerQuiz.active, let mask = answerQuiz.masks.first(where: { $0.id == id }),
              let number = answerMaskPageNumber(mask) else { return false }
        jump(number)
        var state = answerQuiz; state.session.close(); state.mode = .study; state.selected = id
        answerQuiz = state; return true
    }
    private func answerMaskSaveFailed() {
        error = TayyaLocalized("تعذّر تحديث أقنعة الاختبار. لم تتغير ملفات PDF أو القلم الأصلية.")
    }
}
