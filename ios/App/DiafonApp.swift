import SwiftUI
import UIKit

@main
struct DiafonApp: App {
    @UIApplicationDelegateAdaptor private var appDelegate: AppDelegate
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(appDelegate.model)
                .environment(\.locale, Date.turkish)
                .tint(.door)
                .onOpenURL { appDelegate.model.openLink($0) }
                .onChange(of: scenePhase, initial: true) { _, e in
                    appDelegate.model.setActive(e == .active)
                    if e == .active { appDelegate.model.setForeground(true) } else if e == .background { appDelegate.model.setForeground(false) }
                }
        }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    let model: AppModel = {
        #if DEBUG
        if ProcessInfo.processInfo.environment["DIAFON_RESET"] != nil { Identity.key = nil }   // the key stays on the phone even when the app is deleted
        #endif
        return AppModel()
    }()

    func application(_ a: UIApplication, didFinishLaunchingWithOptions o: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        model.start()
        #if DEBUG
        if let s = ProcessInfo.processInfo.environment["DIAFON_SCENE"] { model.showScene(s) }
        #endif
        return true
    }

    func application(_ a: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken j: Data) { model.registerToken("alert", j.hex) }
}

struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ZStack {
            if !model.paired { PairingView().transition(.opacity) }
            else if !model.setupDone { PermissionsView().transition(.opacity) }
            else if model.conversation != nil { ConversationView().transition(.opacity) }
            else if model.ringing { RingingView().transition(.opacity) }
            else { IdleView().transition(.opacity) }
        }
        .animation(.smooth(duration: 0.35), value: model.conversation != nil)
        .animation(.smooth(duration: 0.35), value: model.ringing)
        .animation(.smooth, value: model.paired)
        .animation(.smooth, value: model.setupDone)
        .sensoryFeedback(.success, trigger: model.door) { _, y in y == .opened }
        .sensoryFeedback(.error, trigger: model.message) { _, y in y?.good == false }
        .sensoryFeedback(.warning, trigger: model.ringing) { _, y in y }
    }
}
