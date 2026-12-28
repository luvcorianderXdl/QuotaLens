import SwiftUI

// Run as the smoke entry point. The SMOKE build has a private defaults domain.
extension App {
    func smoke() {
        Task { @MainActor in
            for light in [false,true] {
                for service in ["Codex","Antigravity"] {
                    let icon=ProviderIcon(service:service,light:light)
                    guard let image=icon.icon else {fatalError("Missing resource: "+icon.resource)}
                    precondition(image.isValid && image.size.width == image.size.height)
                }
            }
            func limit(_ label:String,_ percent:Double)->Limit {
                Limit(label:label,percent:percent,reset:nil)
            }
            let labels=agWindows
            var ag=Account(service:"Antigravity",name:"studio@example.com",plan:"Pro",
                           limits:zip(labels,[62.0,28,9,43]).map(limit),stamp:Date())
            var codex=Account(service:"Codex",name:"dev@example.com",plan:"Pro",
                              limits:[limit("每周",38)],stamp:Date())
            let old=Subscription(hidden:[labels[2]],rings:[labels[0]],tint:1,colors:[labels[1]:2],tag:"工作")
            prefs.set(try! JSONEncoder().encode([ag.id:old]),forKey:"subscriptionSettings")
            let migrated=Monitor()
            migrated.rows=[ag]
            precondition(migrated.rings[0].quota?.percent==62 && migrated.tag(ag)=="工作")
            precondition(migrated.subscription(ag).hidden==[labels[2]])
            precondition(!model.lightTheme && !model.seasonal && model.motionLevel == .subtle)
            model.settings=migrated.settings
            model.rows=[codex,ag]
            model.save(ag){$0.rings.insert(labels[1])}
            model.save(codex){$0.rings=Set(codexWindows)}
            precondition(model.rings.count==2 && model.rings[0].quota?.percent==38)
            precondition(model.rings[1].label==labels[1] && model.rings[1].color==palette[2])
            ag.limits[0]=limit(labels[0],28)
            model.rows=[codex,ag]
            precondition(model.rings[1].label==labels[1])
            ag.limits[0]=limit(labels[0],0)
            model.rows=[codex,ag]
            precondition(model.rings[1].quota?.percent==0 && model.rings[1].period=="5h")
            ag.limits.removeFirst(2)
            model.rows=[codex,ag]
            precondition(model.rings[1].quota==nil)
            model.save(ag){$0.rings.insert(labels[2])}
            precondition(model.rings[1].quota?.percent==9 && model.rings[1].badge=="工作")
            model.save(ag){$0.rings=[]}
            precondition(model.subscription(ag).rings.count==3)
            ag.limits=zip(labels,[62.0,28,9,43]).map(limit)
            codex.limits=[limit("5 小时",14),limit("每周",35)]
            model.rows=[codex,ag]
            model.save(ag){$0.rings=[labels[0],labels[1]];$0.hidden=[]}
            model.save(codex){$0.tag="开发"}
            let restored=Monitor()
            restored.rows=[ag,codex]
            precondition(restored.rings[0].quota?.percent==28 && restored.rings[1].quota?.percent==14)
            for m in 1...12 {
                let date=Calendar(identifier:.gregorian).date(from:DateComponents(year:2026,month:m,day:15))!
                precondition(Season.current(date).rawValue == (m/3+3)%4)
            }
            print("PASS restored settings, single and multi-select, ties, missing, zero, weekly-only, ordering and 12 months")
            model.seasonal=true
            model.motionLevel = .medium
            model.updated=Date()
            model.sizing.menu.width=304
            syncStack()
            present(NSEvent.mouseLocation)
            try? await Task.sleep(nanoseconds:350_000_000)
            precondition(model.panelVisible && panel.isVisible)
            for light in [false,true]{
                model.lightTheme=light
                try? await Task.sleep(nanoseconds:350_000_000)
                for (index,view) in [panel.contentView!,ball.contentView!].enumerated(){
                    let rep=view.bitmapImageRepForCachingDisplay(in:view.bounds)!
                    view.cacheDisplay(in:view.bounds,to:rep)
                    let file=CommandLine.arguments[1]+"-\(light)-\(index).png"
                    try! rep.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:file))
                    var matches=0
                    let wanted=light ? 255:0
                    var pixel=[Int](repeating:0,count:rep.samplesPerPixel)
                    for x in stride(from:0,to:rep.pixelsWide,by:6){
                        for y in stride(from:0,to:rep.pixelsHigh,by:6){
                            rep.getPixel(&pixel,atX:x,y:y)
                            if pixel.prefix(3).allSatisfy({$0==wanted}) && (!rep.hasAlpha || pixel[3]==255) {matches+=1}
                        }
                    }
                    precondition(matches>100)
                }
            }
            dismissOutside()
            try? await Task.sleep(nanoseconds:200_000_000)
            precondition(!model.panelVisible)
            let reopened=Monitor()
            precondition(reopened.lightTheme && reopened.seasonal && reopened.motionLevel == .medium)
            print("PASS in-place theme switch, opaque backgrounds, panel visibility, persisted appearance")
            exit(0)
        }
    }
}
