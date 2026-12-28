import SwiftUI
extension App {
    func smoke(){
        Task { @MainActor in
            let sample=Account(service:"Antigravity",name:"studio@example.com",limits:agWindows.map{Limit(label:$0,percent:62,reset:Date()+4500)},stamp:Date())
            model.rows=[sample]
            model.permission = .allowed
            model.save(sample){ $0.tag="工作";$0.alerts=[.low10,.empty,.auth] }
            model.orbEnabled=true
            @MainActor func render<V:View>(_ v:V,_ name:String,_ width:CGFloat) async {
                let host=NSHostingView(rootView:v.frame(width:width).fixedSize(horizontal:false,vertical:true).padding(.vertical,10).background(panelSurface))
                panel.contentView=host
                panel.setFrame(NSRect(x:20,y:20,width:width,height:500),display:true)
                panel.orderFrontRegardless()
                try? await Task.sleep(for:.milliseconds(380))
                panel.setContentSize(host.fittingSize)
                try? await Task.sleep(for:.milliseconds(220))
                let rep=host.bitmapImageRepForCachingDisplay(in:host.bounds)!
                host.cacheDisplay(in:host.bounds,to:rep)
                try! rep.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:CommandLine.arguments[1]+"/"+name+".png"))
                print(name,host.bounds)
                precondition(host.bounds.width<=width+1)
            }
            await render(NotificationSettings(model:model),"notifications",274)
            await render(Customize(model:model,a:sample),"custom",248)
            model.lightTheme=true
            await render(GlobalSettings(model:model,compact:true,done:{}),"global",304)
            print("PASS notification and global settings at minimum panel width")
            exit(0)
        }
    }
}
