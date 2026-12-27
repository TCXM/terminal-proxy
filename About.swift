import SwiftUI
import Sparkle

@MainActor final class Updates: ObservableObject {
    @Published var checks = false
    @Published var installs = false
    static let shared = Updates()
    let controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
    private var window: NSWindow?

    func check() {
        NSApp.activate(ignoringOtherApps: true)
        controller.checkForUpdates(nil)
    }

    func showAbout() {
        if window == nil {
            let w = NSWindow(contentViewController: NSHostingController(rootView: AboutView()))
            w.styleMask = [.titled, .closable]
            w.title = String(format: NSLocalizedString("关于 %@", comment: "About window title"), appName)
            w.isReleasedWhenClosed = false
            w.collectionBehavior = .moveToActiveSpace
            w.center()
            window = w
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

private struct AboutView: View {
    private let repo = URL(string:"https://github.com/TCXM/terminal-proxy")!
    private let updater = Updates.shared.controller.updater
    private let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
    private let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? ""
    @ObservedObject private var settings = Updates.shared

    var body: some View {
        VStack(spacing: 8) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 88, height: 88)
            Text(appName).font(.title.bold())
            Text("版本 \(version) (\(build))").foregroundStyle(.secondary)
            Text("让终端自动跟随 macOS 系统代理。").multilineTextAlignment(.center).padding(.bottom, 8)
            GroupBox {
                VStack(alignment: .leading, spacing: 10) {
                    Toggle("每天自动检查更新", isOn: Binding(get: { settings.checks }, set: {
                        if !$0 { updater.automaticallyDownloadsUpdates = false; settings.installs = false }
                        updater.automaticallyChecksForUpdates = $0
                        settings.checks = updater.automaticallyChecksForUpdates
                    }))
                    Toggle("自动下载并在退出时安装", isOn: Binding(get: { settings.installs }, set: {
                        updater.automaticallyDownloadsUpdates = $0
                        settings.installs = updater.automaticallyDownloadsUpdates
                    })).disabled(!settings.checks)
                    Divider()
                    HStack {
                        Link("版本记录", destination: repo.appendingPathComponent("releases"))
                        Spacer()
                        Button("检查更新…") { Updates.shared.check() }
                    }
                }.padding(8)
            }
            HStack {
                Link("GitHub", destination: repo)
                Text("·")
                Link("反馈问题", destination: repo.appendingPathComponent("issues"))
                Text("·")
                Link("MIT 许可", destination: repo.appendingPathComponent("blob/main/LICENSE"))
            }.padding(.top, 8)
            Text("© 2026 Yuxiao Zhu").font(.caption).foregroundStyle(.secondary)
        }.padding(22).frame(width: 352).fixedSize()
        .onAppear {
            settings.checks = updater.automaticallyChecksForUpdates
            settings.installs = updater.automaticallyDownloadsUpdates
        }
    }
}
