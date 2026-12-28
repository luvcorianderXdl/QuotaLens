import SwiftUI
extension App {
    func smoke(){
        Task { @MainActor in
            model.settings=[:]
            model.diameter=64
            model.orbEnabled=true
            model.updated=Date()
            let services=["Codex","Antigravity","Antigravity"]
            model.rows=services.enumerated().map {i,service in
                let labels=i==0 ? codexWindows:agWindows
                let values=[[86,53],[92,68,78,46],[75,41,94,60]][i]
                return Account(service:service,name:["dev","studio","personal"][i]+"@example.com",plan:i==0 ? "Plus":"Pro",limits:zip(labels,values).map{Limit(label:$0,percent:Double($1),reset:nil)},stamp:Date())
            }
            for (i,a) in model.rows.enumerated(){
                model.settings[a.id]=Subscription(rings:[i==0 ? "5 小时":"Gemini · 每周"],tint:[0,1,5][i],tag:["开发","工作","个人"][i])
            }
            syncStack()
            model.left=false
            var snapshots=[NSImage]()
            @MainActor func capture(_ view:NSView)->NSImage {
                let rep=view.bitmapImageRepForCachingDisplay(in:view.bounds)!
                view.cacheDisplay(in:view.bounds,to:rep)
                var black=0
                for x in stride(from:0,to:rep.pixelsWide,by:7){
                    for y in stride(from:0,to:rep.pixelsHigh,by:7){
                        if let c=rep.colorAt(x:x,y:y)?.usingColorSpace(.sRGB),c.alphaComponent==1,c.redComponent==0,c.greenComponent==0,c.blueComponent==0 {black+=1}
                    }
                }
                print("opaque #000000 samples",black)
                precondition(black>100)
                let img=NSImage(size:view.bounds.size)
                img.addRepresentation(rep)
                return img
            }
            for menu in [true,false]{
                present(menu ? NSEvent.mouseLocation:nil)
                try? await Task.sleep(nanoseconds:400_000_000)
                precondition(panel.isVisible && ball.isVisible)
                let click=NSEvent.mouseEvent(with:.leftMouseDown,location:NSPoint(x:80,y:80),modifierFlags:[],timestamp:0,windowNumber:panel.windowNumber,context:nil,eventNumber:1,clickCount:1,pressure:1)!
                localClick(click)
                precondition(panel.isVisible)
                snapshots.append(capture(panel.contentView!))
                if menu {dismissOutside()} else {
                    panel.resignKey()
                    try? await Task.sleep(nanoseconds:100_000_000)
                }
                precondition(!panel.isVisible && ball.isVisible)
            }
            let orb=capture(ball.contentView!)
            let size=NSSize(width:snapshots[0].size.width+snapshots[1].size.width+122,height:max(snapshots[0].size.height,snapshots[1].size.height)+32)
            let image=NSImage(size:size)
            image.lockFocus()
            NSColor(srgbRed:0.085,green:0.095,blue:0.12,alpha:1).setFill()
            NSRect(origin:.zero,size:size).fill()
            for (i,shot) in snapshots.enumerated(){
                shot.draw(at:NSPoint(x:14+CGFloat(i)*(snapshots[0].size.width+14),y:size.height-shot.size.height-16),from:.zero,operation:.sourceOver,fraction:1)
            }
            orb.draw(at:NSPoint(x:size.width-orb.size.width,y:floor((size.height-orb.size.height)/2)),from:.zero,operation:.sourceOver,fraction:1)
            image.unlockFocus()
            let bitmap=NSBitmapImageRep(data:image.tiffRepresentation!)!
            let output=URL(fileURLWithPath:CommandLine.arguments[1])
            try! bitmap.representation(using:.png,properties:[:])!.write(to:output)
            print("PASS menu and orb inside/outside, retained edge control")
            exit(0)
        }
    }
}
