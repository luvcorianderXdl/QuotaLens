import SwiftUI

@main struct ManualTests{
    @MainActor static func main() async throws{
        _=NSApplication.shared
        let key="test."+UUID().uuidString
        let a=Account(service:"Codex",name:"demo@example.com",limits:[Limit(label:"5 小时",percent:72,reset:nil)],stamp:Date(),source:codexFile)
        var switched=a
        switched.name="another@example.com"
        defer {prefs.removeObject(forKey:key)}
        var calls=[[String]]()
        func makeMonitor()->Monitor{
            let m=Monitor()
            m.rosterKey=key
            m.query={paths in calls.append(paths);return ConnectionResult(rows:[a])}
            m.start(previousDomain:[:])
            m.timer?.invalidate()
            return m
        }
        let m=makeMonitor()
        m.refresh()
        precondition(m.rows.isEmpty && calls.isEmpty)
        m.discover(false)
        while m.busy {try await Task.sleep(nanoseconds:10_000_000)}
        precondition(calls.count==1 && m.rows.isEmpty && m.candidates.count==1)
        m.addSelected(a)
        let r=makeMonitor()
        precondition(!r.busy && calls.count==1)
        r.refresh()
        while r.busy {try await Task.sleep(nanoseconds:10_000_000)}
        precondition(calls.count==2 && calls.last==[codexFile] && r.rows.first?.id==a.id)
        r.applyRefresh(ConnectionResult(rows:[switched]))
        precondition(r.rows.first?.id==a.id && r.rows.first?.live==false)
        r.remove(a.source)
        r.applyRefresh(ConnectionResult(rows:[a]))
        precondition(makeMonitor().rows.isEmpty && calls.count==2)
        let migrationKey="test."+UUID().uuidString
        defer { prefs.removeObject(forKey:migrationKey) }
        let b=Account(service:"Antigravity",name:"test@example.org",limits:a.limits,stamp:Date(),source:agySource)
        var expired=[b,a]
        for i in expired.indices{expired[i].stamp=Date().addingTimeInterval(-1200)}
        let legacy=ManualRoster(accounts:expired,hidden:[b.id])
        let data=try JSONEncoder().encode(legacy)
        let stale="manualRoster."+hashID("old installation")
        let upgraded="manualRoster."+hashID("other installation")
        let empty=try JSONEncoder().encode(ManualRoster())
        var checks=[[String]]()
        func upgrade(_ domain:[String:Any]) async throws ->Monitor {
            let monitor=Monitor()
            monitor.rosterKey=migrationKey
            monitor.query={paths in checks.append(paths);return ConnectionResult(rows:[a,b])}
            monitor.start(previousDomain:domain)
            monitor.timer?.invalidate()
            while monitor.busy{try await Task.sleep(nanoseconds:10_000_000)}
            return monitor
        }
        let u=try await upgrade([stale:data,upgraded:data])
        precondition(u.rows.map(\.id)==[b.id,a.id] && u.visible.map(\.id)==[a.id])
        precondition(checks==[[agySource,codexFile]] && !u.login && u.rows.allSatisfy{$0.live})
        let next=try await upgrade([upgraded:empty])
        precondition(next.rows.map(\.id)==[b.id,a.id] && next.hidden==[b.id])
        precondition(checks.count==1)
        next.remove(agySource)
        next.remove(codexFile)
        let removed=try await upgrade([stale:data])
        precondition(removed.rows.isEmpty && checks.count==1)
        prefs.removeObject(forKey:migrationKey)
        let conflict=try await upgrade([stale:data,upgraded:empty])
        precondition(conflict.previousLists.count==2 && checks.count==1 && conflict.rows.isEmpty)
        conflict.restoreRoster(legacy)
        while conflict.busy{try await Task.sleep(nanoseconds:10_000_000)}
        precondition(conflict.rows.count==2 && checks.count==2 && conflict.previousLists.isEmpty)
        prefs.removeObject(forKey:migrationKey)
        let clean=try await upgrade(["last":data])
        precondition(clean.rows.isEmpty && checks.count==2)
        print("PASS manual opt-in, upgrade, order, hidden, restart, switch, removal, conflicts and clean install")
        if CommandLine.arguments.count>1 {
            let empty=Monitor(),b=Monitor()
            for current in [empty,b] {current.installedAgy=true;current.installedCodex=true}
            b.lookingFor="Antigravity"
            b.candidates=["work@example.com","personal@example.com"].enumerated().map{i,name in
                Account(service:"Antigravity",name:name,limits:a.limits,stamp:Date(),source:i==0 ? agySource:agyRoot+UUID().uuidString)
            }
            let body=HStack(alignment:.top,spacing:14){
                ForEach([empty,b],id:\.selfID){current in
                    Connect(model:current){}.frame(width:364).padding(.top,16).background(Color(nsColor:.windowBackgroundColor),in:RoundedRectangle(cornerRadius:20))
                }
            }.padding(16).background(Color(red:0.06,green:0.07,blue:0.09))
            let h=NSHostingView(rootView:body)
            h.frame.size=h.fittingSize
            let bitmap=h.bitmapImageRepForCachingDisplay(in:h.bounds)!
            h.cacheDisplay(in:h.bounds,to:bitmap)
            try bitmap.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:CommandLine.arguments[1]))
        }
    }
}
extension Monitor {var selfID:ObjectIdentifier{ObjectIdentifier(self)}}
