import Foundation
import NimbusCore

extension WindowModel {
    /// Apunta el curso propuesto y abre Ajustes para poner cuántas lecciones tiene, que no se saben.
    func addProposedCourse(_ proposal: CourseProposal) {
        guard answers(proposal) else { return }
        let course = Course(name: proposal.name, totalLessons: 0)
        app.settings.courses.append(course)
        // Aunque luego se le cambie el nombre.
        app.settings.settle(proposal.name)
        rebuild()
        fillLessons(course.id)
    }

    /// Abre Ajustes en el campo de las lecciones de ese curso.
    func fillLessons(_ id: UUID) {
        app.courseToFill = id
        app.onOpenSettings(.courses)
    }

    func declineProposedCourse(_ proposal: CourseProposal) {
        guard answers(proposal) else { return }
        let name = proposal.name
        app.settings.settle(name)
        rebuild()
        say("No lo añado.") { [weak self] in
            self?.app.settings.forgetSettled(name)
            self?.rebuild()
        }
    }

    /// Solo vale la pulsación sobre lo que se sigue proponiendo, y un doble clic no contesta dos propuestas.
    private func answers(_ proposal: CourseProposal) -> Bool {
        rebuild()
        guard proposal == courseProposal, Date().timeIntervalSince(lastProposalAnswer) > 0.6 else { return false }
        lastProposalAnswer = Date()
        return true
    }
}
