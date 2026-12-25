import BackgroundTasks
import NimbusCore
import UIKit
import WidgetKit

/// Lo que se hace al salir y cuando iPadOS deja un rato en segundo plano.
@MainActor enum PadRefresh {
    /// El de `BGTaskSchedulerPermittedIdentifiers`.
    nonisolated static let identifier = "io.github.yagohehe.bob0.lectura"

    static func schedule() {
        let request = BGAppRefreshTaskRequest(identifier: identifier)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 3600)
        // Sin permiso o en el simulador falla: no pasa nada.
        try? BGTaskScheduler.shared.submit(request)
    }

    /// Como mucho 30 s. Sin cuenta conectada la lectura no hace nada; los avisos y los widgets se rehacen igual.
    static func run(_ model: AppModel) async {
        schedule()
        while !model.isStarted, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(100)) }
        guard !Task.isCancelled else { return }
        PadWidgets.collect(into: model)
        // La lectura no se corta: si tarda, se deja por el camino y se repone con lo que haya. Pasarse del plazo cierra la app.
        var isDone = false
        Task {
            await model.refresh()
            isDone = true
        }
        let limit = ContinuousClock.now + .seconds(20)
        while !isDone, !Task.isCancelled, ContinuousClock.now < limit { try? await Task.sleep(for: .milliseconds(100)) }
        await settle(model)
    }

    /// Al salir: que los widgets y los avisos se queden con lo último.
    static func leaving(_ model: AppModel) {
        schedule()
        var task = UIBackgroundTaskIdentifier.invalid
        func end() {
            guard task != .invalid else { return }
            UIApplication.shared.endBackgroundTask(task)
            task = .invalid
        }
        task = UIApplication.shared.beginBackgroundTask { MainActor.assumeIsolated { end() } }
        Task {
            await settle(model)
            end()
        }
    }

    private static func settle(_ model: AppModel) async {
        model.widgetsChanged()
        await model.widgets?.settle()
        await PadNotices.shared.reschedule()
    }
}
