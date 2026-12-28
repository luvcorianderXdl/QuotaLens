import AppKit

@main @MainActor struct Uninstaller {
    static let fm=FileManager.default
    static var running:[NSRunningApplication]{
        NSRunningApplication.runningApplications(withBundleIdentifier:CleanupPlan.domain).filter{!$0.isTerminated}
    }
    static func candidates() -> [URL] {
        let own=Bundle.main.bundleURL
        let nested=own.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        var urls=[nested,URL(fileURLWithPath:"/Applications/QuotaLens.app"),fm.homeDirectoryForCurrentUser.appendingPathComponent("Applications/QuotaLens.app")]
        urls += running.compactMap{$0.bundleURL}
        var seen=Set<String>()
        return urls.filter{url in
            guard url.pathExtension=="app",url.resolvingSymlinksInPath().path==url.path,
                  !url.path.hasPrefix("/Volumes/"),!url.path.contains("/.Trash/"),
                  !url.path.contains("/AppTranslocation/"),Bundle(url:url)?.bundleIdentifier==CleanupPlan.domain,
                  Bundle(url:url)?.executableURL?.lastPathComponent=="QuotaLens" else{return false}
            return seen.insert(url.path).inserted
        }
    }
    static func show(_ title:String,_ text:String){
        let alert=NSAlert()
        alert.messageText=title;alert.informativeText=text
        NSApp.activate(ignoringOtherApps:true)
        alert.runModal()
    }
    static func confirmation(count:Int,installed:[URL])->NSAlert{
            let confirm=NSAlert()
            confirm.alertStyle = .warning
            confirm.messageText=installed.isEmpty ? "清除 QuotaLens 的本机数据？":"卸载 QuotaLens 并清除数据？"
            let whereTo=installed.isEmpty ? "仅清理当前用户的数据。若应用仍在其他位置，请单独移除。":"以下应用将移入废纸篓。\n"+installed.map{$0.path}.joined(separator:"\n")
            confirm.informativeText="将退出 QuotaLens，永久删除 \(count) 个独立登录目录（包括已断开的连接）、额度与用量缓存、账号名称和偏好设置。下次使用独立账号需要重新登录。\n\n保留默认 Codex、反重力及其他应用的数据。不注销云端账号或取消订阅。\n\n"+whereTo
            confirm.addButton(withTitle:"取消").keyEquivalent="\r"
            let remove=confirm.addButton(withTitle:installed.isEmpty ? "清除数据":"卸载并清除数据")
            remove.hasDestructiveAction=true
            return confirm
    }
    static func main(){
        let app=NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.activate(ignoringOtherApps:true)
        do{
            let plan=CleanupPlan(library:fm.homeDirectoryForCurrentUser.appendingPathComponent("Library"))
            let count=try plan.targets().filter{UUID(uuidString:$0.lastPathComponent) != nil}.count
            let installed=candidates()
            let confirm=confirmation(count:count,installed:installed)
            guard confirm.runModal()==NSApplication.ModalResponse.alertSecondButtonReturn else{return}
            for other in running { _=other.terminate() }
            let until=Date().addingTimeInterval(80)
            while !running.isEmpty && Date()<until{RunLoop.current.run(until:Date().addingTimeInterval(0.15))}
            guard running.isEmpty else{throw CleanError("QuotaLens 仍在运行。请关闭登录窗口并退出后重试。")}
            for url in installed{
                guard candidates().contains(where:{$0.path==url.path}) else{throw CleanError("应用位置已改变，请重新检查。")}
                if Bundle(url:url)?.object(forInfoDictionaryKey:"QuotaLensLoginItem") as? Bool == true,
                   let executable=Bundle(url:url)?.executableURL {
                    let process=Process()
                    process.executableURL=executable
                    process.arguments=["--unregister-login-item"]
                    try process.run()
                    process.waitUntilExit()
                    guard process.terminationStatus==0 else{throw CleanError("无法取消登录启动，请在系统设置的登录项中关闭 QuotaLens 后重试。")}
                }
                try fm.trashItem(at:url,resultingItemURL:nil)
            }
            guard running.isEmpty else{throw CleanError("应用又启动了，请退出后重新清理。")}
            let kept=try plan.run()
            let detail=kept.isEmpty ? "已检查当前用户的独立登录目录、缓存和偏好设置。" : "保留了包含其他文件的目录。\n"+kept.joined(separator:"\n")
            show(installed.isEmpty ? "本机数据已清除":"QuotaLens 已卸载",detail)
        }catch{
            show("清理未完成",error.localizedDescription+"\n\n可从安装镜像再次运行“卸载 QuotaLens”。")
        }
    }
}
