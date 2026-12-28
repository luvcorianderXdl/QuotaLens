import SwiftUI
extension App {
    func smoke(){
        Task { @MainActor in
            let t=Date()
            let a=Account(service:"Codex",name:"dev@example.org",plan:"Plus",limits:[Limit(label:"5 小时",percent:62,reset:t+1200),Limit(label:"每周",percent:34,reset:t+9000)],stamp:t-180,source:codexFile)
            var b=Account(service:"Antigravity",name:"studio@example.org",limits:agWindows.map{Limit(label:$0,percent:45,reset:t+5000)},stamp:t-1200,source:agySource)
            b.delay=PollDelay.after(Failure("登录失效",401),previous:nil,now:t)
            b.issue="授权异常，请核对登录或权限 · 已暂停自动刷新 · 历史记录"
            model.orbEnabled=false
            model.rows=[a,b]
            model.rename(a,"开发")
            model.rename(b,"工作")
            model.updated=t
            model.appearanceMode=2
            precondition(model.lightTheme==Monitor.systemLight && Monitor().followSystem)
            model.appearanceMode=0
            precondition(!model.lightTheme && !Monitor().followSystem)
            model.sizing.menu.width=304
            present(NSEvent.mouseLocation)
            try? await Task.sleep(for:.milliseconds(650))
            @MainActor func capture(_ view:NSView,_ key:String) {
                let rep=view.bitmapImageRepForCachingDisplay(in:view.bounds)!
                view.cacheDisplay(in:view.bounds,to:rep)
                try! rep.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:CommandLine.arguments[1]+"/"+key+".png"))
                print(key,view.bounds)
                precondition(view.bounds.width<=305)
            }
            capture(panel.contentView!,"accounts")
            model.appearanceMode=1
            let host=NSHostingView(rootView:VStack(spacing:10){
                AppearanceControls(model:model)
                SystemControls()
            }.padding(12).frame(width:304).fixedSize(horizontal:false,vertical:true).background(panelSurface))
            panel.contentView=host
            panel.setContentSize(host.fittingSize)
            try? await Task.sleep(for:.milliseconds(420))
            capture(host,"settings")
            print("PASS minimum width, account controls, theme preference and release panel")
            exit(0)
        }
    }
}
