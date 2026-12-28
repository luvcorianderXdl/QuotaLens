import SwiftUI
extension App {
    func smoke(){
        Task { @MainActor in
            let screen=NSScreen.main!
            let area=screen.visibleFrame
            let view=ball.contentView as! Handle
            model.sizing=BubbleSizing()
            model.diameter=64
            model.orbEnabled=true
            prefs.set(displayID(screen),forKey:"orbScreen")
            prefs.set(true,forKey:"orbLeft")
            prefs.set(0.5,forKey:"orbY")
            let accounts=["Codex","Antigravity","Antigravity"].enumerated().map{i,service in
                Account(service:service,name:"demo\(i)@example.com",limits:[Limit(label:i==0 ? "5 小时":"Gemini · 每周",percent:[86,68,41][i],reset:nil)],stamp:Date())
            }
            model.rows=accounts
            for (i,a) in accounts.enumerated(){
                model.settings[a.id]=Subscription(rings:[model.preferredRing(a)],tint:[0,1,5][i],tag:["开发","工作","个人"][i])
            }
            syncStack()
            var shots=[NSImage]()
            @MainActor func snapshot() async {
                try? await Task.sleep(nanoseconds:320_000_000)
                let rep=view.bitmapImageRepForCachingDisplay(in:view.bounds)!
                view.cacheDisplay(in:view.bounds,to:rep)
                let image=NSImage(size:view.bounds.size)
                image.addRepresentation(rep)
                shots.append(image)
            }
            await snapshot()
            let start=NSPoint(x:ball.frame.midX,y:ball.frame.midY)
            view.beginDrag(at:start)
            view.drag(to:NSPoint(x:start.x,y:start.y+40))
            precondition(!model.orbDetached && view.dragging)
            let center=NSPoint(x:area.midX+10,y:area.midY)
            view.drag(to:center)
            precondition(model.orbDetached)
            await snapshot()
            precondition(view.hitTest(NSPoint(x:2,y:3))==nil)
            precondition(view.hitTest(NSPoint(x:view.bounds.midX,y:view.bounds.midY))===view)
            view.endDrag(at:center)
            await snapshot()
            precondition(!model.orbDetached && !view.dragging && !model.left && ball.frame.maxX==area.maxX)
            model.rows=Array(accounts.prefix(1))
            syncStack()
            view.beginDrag(at:NSPoint(x:ball.frame.midX,y:ball.frame.midY))
            let leftPoint=NSPoint(x:area.midX-50,y:area.midY)
            view.drag(to:leftPoint)
            await snapshot()
            view.endDrag(at:leftPoint)
            precondition(!model.orbDetached && model.left && ball.frame.minX==area.minX)
            for diameter in stride(from:44.0,through:88.0,by:2){
                let scale=diameter/64
                for left in [false,true]{
                    for count in [1,3]{
                        let size=DockSizing.size(count:count,scale:scale)
                        for lift in [0.0,0.25,0.5,0.75,1.0]{
                            let span=Double(count-1)*DockSizing.step*scale
                            let shape=DockContour(left:left,span:span,lift:lift)
                            let path=shape.path(in:CGRect(origin:.zero,size:size))
                            if lift==1 {
                                let bounds=path.boundingRect
                                precondition(abs(bounds.width+span-bounds.height)<0.01)
                            }
                            for index in 0..<count{
                                let y=size.height/2+(Double(index)-Double(count-1)/2)*DockSizing.step*scale
                                for deg in stride(from:0,to:360,by:5){
                                    let t=Double(deg)*Double.pi/180
                                    precondition(path.contains(CGPoint(x:size.width/2+cos(t)*32*scale,y:y+sin(t)*32*scale)))
                                }
                            }
                        }
                    }
                }
            }
            print("PASS docked vertical drag, detached hit test, left/right snap, all ring bounds")
            if CommandLine.arguments.count>1{
                let canvas=NSImage(size:NSSize(width:750,height:366))
                canvas.lockFocus()
                NSColor(srgbRed:0.06,green:0.07,blue:0.09,alpha:1).setFill()
                NSRect(origin:.zero,size:canvas.size).fill()
                for (i,img) in shots.enumerated(){
                    let x=CGFloat(i)*184+13
                    let label=["左侧吸附","拖动中","右侧吸附","单账号拖动"][i] as NSString
                    let box=NSRect(x:x,y:14,width:172,height:298)
                    NSColor(srgbRed:0.15,green:0.17,blue:0.21,alpha:1).setFill()
                    NSBezierPath(roundedRect:box,xRadius:14,yRadius:14).fill()
                    let tx=i==0 ? x:i==2 ? box.maxX-img.size.width:box.midX-img.size.width/2
                    img.draw(at:NSPoint(x:tx,y:box.midY-img.size.height/2),from:.zero,operation:.sourceOver,fraction:1)
                    let attrs:[NSAttributedString.Key:Any]=[.font:NSFont.systemFont(ofSize:14,weight:.semibold),.foregroundColor:i%2==1 ? NSColor.systemMint:NSColor.white]
                    label.draw(at:NSPoint(x:box.midX-label.size(withAttributes:attrs).width/2,y:329),withAttributes:attrs)
                }
                canvas.unlockFocus()
                let data=NSBitmapImageRep(data:canvas.tiffRepresentation!)!.representation(using:.png,properties:[:])!
                try! data.write(to:URL(fileURLWithPath:CommandLine.arguments[1]))
            }
            exit(0)
        }
    }
}
