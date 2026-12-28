import SwiftUI
extension App {
    func smoke(){
        Task { @MainActor in
            let t=Date()
            let a=Account(service:"Antigravity",name:"studio@example.com",limits:[
                Limit(label:agWindows[0],percent:42,reset:t+180),
                Limit(label:agWindows[1],percent:0,reset:t+86400),
                Limit(label:agWindows[2],percent:95,reset:t+7200)],stamp:t)
            var b=a
            b.name="other@example.com"
            model.rows=[a,b]
            model.save(a){$0.rings=[agWindows[0]];$0.tag="工作"}
            model.save(b){$0.rings=[agWindows[1]];$0.tag="个人"}
            var cursor=CGPoint(x:-5000,y:-5000)
            pointerPosition={cursor}
            syncStack()
            guard let view=ball.contentView as? Handle else{fatalError()}
            let frame=ball.frame
            cursor=CGPoint(x:frame.midX,y:frame.maxY-55)
            view.pointChanged(cursor)
            precondition(model.rings[0].isNearReset(at:t) && !model.rings[0].isNearReset(at:t+180))
            precondition(model.rings[1].exhausted && !model.rings[0].exhausted)
            try? await Task.sleep(for:.milliseconds(550))
            @MainActor func capture(_ name:String,_ view:NSView){
                let rep=view.bitmapImageRepForCachingDisplay(in:view.bounds)!
                view.cacheDisplay(in:view.bounds,to:rep)
                try! rep.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:CommandLine.arguments[1]+"/"+name+".png"))
            }
            capture("orb",view)
            view.scroll(1,false)
            precondition(model.rings[0].label==agWindows[1] && model.ringLabel(a)==agWindows[0])
            view.scroll(1,false)
            precondition(model.rings[0].label==agWindows[2] && model.rings[1].label==agWindows[1])
            try? await Task.sleep(for:.milliseconds(250))
            capture("preview",preview.contentView!)
            try? await Task.sleep(for:.seconds(3.1))
            precondition(model.rings[0].label==agWindows[0])
            view.scroll(-1,false)
            precondition(model.rings[0].label==agWindows[2])
            cursor=CGPoint(x:-5000,y:-5000)
            view.pointChanged(nil)
            precondition(model.rings[0].label==agWindows[0])
            try? await Task.sleep(for:.seconds(2.9))
            precondition(model.dimmed)
            cursor=CGPoint(x:frame.midX,y:frame.maxY-55)
            view.pointChanged(cursor)
            precondition(!model.dimmed)
            model.capacity=1
            view.scroll(1,true)
            precondition(model.page==1)
            view.scroll(-1,true)
            model.scrollPreview=false
            view.scroll(1,false)
            precondition(model.page==1)
            print("PASS lock, breath, temporary wheel, wraparound, timeout, exit, fade, restore and paging")
            exit(0)
        }
    }
}
