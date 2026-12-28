import SwiftUI
extension App {
    func smoke(){
        Task { @MainActor in
            let now=Date()
            let a=Account(service:"Codex",name:"dev@example.com",plan:"Plus",limits:[Limit(label:"5 小时",percent:38,reset:now+3600)],stamp:now)
            let b=Account(service:"Antigravity",name:"studio@example.com",plan:"Pro",limits:zip(agWindows,[65.0,39,80,77]).map{Limit(label:$0,percent:$1,reset:now+7200)},stamp:now)
            let bounds=CGRect(x:-1800,y:0,width:1800,height:1200)
            precondition(FullScreenCheck.fills(bounds,display:bounds))
            precondition(!FullScreenCheck.fills(bounds.insetBy(dx:0,dy:25),display:bounds))
            precondition(!FullScreenCheck.fills(CGRect(x:0,y:0,width:1800,height:1200),display:bounds))
            precondition(quotaCountdown(now+3660,at:now)=="1小时 1分后重置")
            precondition(quotaCountdown(nil,at:now)=="重置时间未知")
            precondition(!model.autoTuck && !model.hideInFullScreen && model.hoverEnabled)
            model.rows=[a,b]
            model.rename(b,"工作")
            var cursor=CGPoint(x:-20000,y:-20000)
            pointerPosition={cursor}
            var covered=false
            fullScreenDetector={_ in covered}
            syncStack()
            guard let view=ball.contentView as? Handle else{fatalError()}
            let full=ball.frame
            cursor=CGPoint(x:full.midX,y:full.maxY-55)
            view.pointChanged(cursor)
            try? await Task.sleep(nanoseconds:180_000_000)
            precondition(!preview.isVisible)
            cursor.y-=70
            view.pointChanged(cursor)
            try? await Task.sleep(nanoseconds:630_000_000)
            precondition(preview.isVisible && hoverID==b.id && !preview.isKeyWindow && !panel.isVisible)
            precondition(!preview.frame.intersects(full) && preview.frame.height>190 && ball.screen!.visibleFrame.contains(preview.frame))
            let root=preview.contentView!
            let image=root.bitmapImageRepForCachingDisplay(in:root.bounds)!
            root.cacheDisplay(in:root.bounds,to:image)
            try! image.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:CommandLine.arguments[1]))
            view.pointChanged(nil)
            precondition(!preview.isVisible)
            cursor=CGPoint(x:full.midX+1000,y:full.midY)
            model.autoTuck=true
            try? await Task.sleep(nanoseconds:1_100_000_000)
            precondition(model.tucked && ball.frame.width==10 && ball.isVisible)
            cursor=CGPoint(x:ball.frame.midX,y:ball.frame.midY)
            view.pointChanged(cursor)
            precondition(!model.tucked && ball.frame==full)
            model.hideInFullScreen=true
            covered=true
            checkScreen()
            precondition(!ball.isVisible && !preview.isVisible)
            covered=false
            checkScreen()
            precondition(ball.isVisible && model.orbEnabled)
            model.autoTuck=false
            model.hideInFullScreen=false
            precondition(screenCheck==nil && ball.frame==full)
            print("PASS hover delay, switch, preview bounds, dismissal, tuck and reveal, fullscreen detector and restoration")
            exit(0)
        }
    }
}
