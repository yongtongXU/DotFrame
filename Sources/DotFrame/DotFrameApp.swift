import SwiftUI
import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

@main
struct DotFrameApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model = Studio()
    var body: some Scene {
        Window("DotFrame",id:"workspace") {
            Workspace(model:model).onAppear { model.start() }
                .onOpenURL { model.open($0) }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width:1120,height:744)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing:.newItem) {
                Button("打开素材…") { model.choose() }.keyboardShortcut("o")
                Button(model.isText ? "编辑文本…" : "输入文本…") { model.editingText = true }
                    .keyboardShortcut("t").disabled(model.editingText || model.loading)
                Button("复制字符画") { model.copy() }.keyboardShortcut("c",modifiers:[.command,.shift])
                Button("复制MD") { model.copy(markdown:true) }.keyboardShortcut("c",modifiers:[.command,.option])
                    .disabled(model.preview == nil)
                Button("保存文本…") { model.save(.txt) }.keyboardShortcut("s")
                    .disabled(model.preview == nil || model.progress != nil)
            }
        }
    }
}
