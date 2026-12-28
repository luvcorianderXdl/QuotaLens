import Foundation
@main struct CleanupTests {
    static func main() throws {
        let fm=FileManager.default
        let root=fm.temporaryDirectory.appendingPathComponent(UUID().uuidString).resolvingSymlinksInPath()
        let domain="local.xdl.QuotaLensTest."+UUID().uuidString
        let plan=CleanupPlan(library:root.appendingPathComponent("Library"),domain:domain)
        func seed(_ url:URL)throws{
            try fm.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true)
            try Data("test".utf8).write(to:url)
        }
        func exists(_ url:URL)->Bool{fm.fileExists(atPath:url.path)}
        let own=plan.base
        let codex=own.appendingPathComponent("Logins/"+UUID().uuidString)
        let agy=own.appendingPathComponent("Antigravity/"+UUID().uuidString)
        let orphan=own.appendingPathComponent("Antigravity/"+UUID().uuidString)
        let retained=own.appendingPathComponent("other.txt")
        let defaultAgy=root.appendingPathComponent(".gemini/default")
        let defaultCodex=root.appendingPathComponent(".codex/default")
        let outside=plan.library.appendingPathComponent("Caches/other.app/keep")
        for item in [defaultAgy,defaultCodex,outside,retained,plan.preference,own.appendingPathComponent("usage-v1.json"),own.appendingPathComponent("quota-v1.sqlite"),own.appendingPathComponent("quota-v1.sqlite-journal"),agy.appendingPathComponent(".gemini/config/test"),codex.appendingPathComponent("auth.json"),orphan.appendingPathComponent("cancelled")] {try seed(item)}
        for item in plan.auxiliary {try seed(item.appendingPathComponent("fixture"))}
        try fm.createSymbolicLink(at:agy.appendingPathComponent("nested"),withDestinationURL:defaultAgy.deletingLastPathComponent())
        UserDefaults.standard.setPersistentDomain(["files":[outside.path],"unrelated":"fixture"],forName:domain)
        let bad=own.appendingPathComponent("Logins/"+UUID().uuidString)
        try fm.createSymbolicLink(at:bad,withDestinationURL:defaultCodex.deletingLastPathComponent())
        do{_=try plan.run();fatalError("must refuse symlink")}catch is CleanError{}
        precondition(exists(defaultCodex) && exists(agy) && exists(codex))
        try fm.removeItem(at:bad)
        let kept=try plan.run()
        precondition(!exists(agy) && !exists(codex) && !exists(orphan) && !exists(plan.preference))
        precondition(exists(retained) && exists(defaultCodex) && exists(defaultAgy) && exists(outside) && kept.count==1)
        precondition(!plan.auxiliary.contains(where:exists))
        try fm.removeItem(at:retained)
        _=try plan.run()
        _=try plan.run()
        precondition(!exists(own) && exists(defaultAgy) && exists(defaultCodex))
        try fm.removeItem(at:root)
        print("PASS: isolated login folders, leftovers, usage, preferences, auxiliary caches, symlinks, shared data, repeated cleanup")
    }
}
