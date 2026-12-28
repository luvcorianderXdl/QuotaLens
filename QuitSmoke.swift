import SwiftUI
extension App {
    func smoke(){
        Task { @MainActor in
            model.rosterKey="quit-test-"+UUID().uuidString
            model.start()
            let menu=statusMenu()
            precondition(menu.items.last?.title=="退出 QuotaLens")
            precondition(menu.items.last?.target === NSApp)
            precondition(menu.items.last?.action == #selector(NSApplication.terminate(_:)))
            let initial=model.orbEnabled
            menu.performActionForItem(at:0)
            precondition(model.orbEnabled != initial)
            statusMenu().performActionForItem(at:0)
            precondition(model.orbEnabled==initial)
            model.installedAgy=true;model.installedCodex=true
            present(NSEvent.mouseLocation,setup:true)
            try! await Task.sleep(nanoseconds:500_000_000)
            let h=panel.contentView!
            let bitmap=h.bitmapImageRepForCachingDisplay(in:h.bounds)!
            h.cacheDisplay(in:h.bounds,to:bitmap)
            try! bitmap.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:CommandLine.arguments[1]))
            NotificationCenter.default.addObserver(forName:NSApplication.willTerminateNotification,object:nil,queue:.main){_ in
                MainActor.assumeIsolated {
                    precondition(self.model.stopping && self.model.timer?.isValid==false && !self.model.login)
                    print("PASS quit and timer shutdown")
                }
            }
            let child=Process()
            child.executableURL=URL(fileURLWithPath:"/bin/sleep")
            child.arguments=["25"]
            try! QuotaProcesses.shared.launch(child)
            print("probe",child.processIdentifier)
            model.busy=true
            menu.performActionForItem(at:menu.items.count-1)
        }
    }
}
