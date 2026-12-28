import SwiftUI
extension App {
    func smoke(){
        Task { @MainActor in
            model.sizing=BubbleSizing()
            var errors=0
            func check(_ value:Bool,_ label:String){if !value{print("FAIL",label);errors+=1}}
            for f in [NSRect(x:-3024,y:30,width:3024,height:1610),NSRect(x:0,y:-200,width:1366,height:690)] {
                for left in [false,true] {
                    for n:CGFloat in [-1,0.5,2]{
                        let orb=Layout.orb(in:f,left:left,fraction:n)
                        check(f.contains(orb),"orb bounds")
                        for h:CGFloat in [260,590,3000]{
                            let menu=Layout.list(in:f,menuX:left ? f.minX:f.maxX,ball:orb,height:h)
                            let side=Layout.list(in:f,menuX:nil,ball:orb,height:h)
                            check(menu.width==332 && side.width==364,"menu and side widths")
                            check(f.contains(menu) && f.contains(side) && !side.intersects(orb),"bounds")
                        }
                    }
                }
            }
            let a=Account(service:"Codex",name:"test@example.org",limits:[Limit(label:"每周",percent:50,reset:Date()),Limit(label:"5 小时",percent:90,reset:nil)],stamp:Date())
            func rows(_ n:Int)->[Account]{(0..<n).map{var b=a;b.workspace=String($0);return b}}
            model.diameter=64
            model.orbEnabled=true
            model.settings=[:]
            model.rows=rows(1)
            syncStack()
            for s in NSScreen.screens {
                for x in [s.visibleFrame.minX+100,s.visibleFrame.maxX-100]{
                    let p=NSPoint(x:x,y:s.visibleFrame.midY)
                    ball.setFrameOrigin(p)
                    // Layout.orb aligns the position to whole points, including on odd-height screens.
                    let expectedY=round(ball.frame.minY)
                    handle(p)
                    let edge=x<s.visibleFrame.midX ? s.visibleFrame.minX : s.visibleFrame.maxX-74
                    check(ball.frame.minX==edge && ball.frame.minY==expectedY,"snap")
                }
            }
            model.rows=rows(1)
            handle(nil)
            check(panel.isVisible,"expand")
            handle(nil)
            check(!panel.isVisible,"collapse")
            present(nil)
            try? await Task.sleep(nanoseconds:400000000)
            let small=panel.frame.height
            print("1:",panel.frame)
            check(small>250 && small<340,"small")
            model.rows=rows(3)
            try? await Task.sleep(nanoseconds:300000000)
            print("3:",panel.frame)
            check(panel.frame.height>small+220,"grow")
            model.rows=rows(30)
            try? await Task.sleep(nanoseconds:300000000)
            print("30:",panel.frame)
            check(panel.frame.height==screen!.visibleFrame.height-16,"cap")
            model.rows=rows(1)
            try? await Task.sleep(nanoseconds:300000000)
            check(panel.frame.height==small,"shrink")
            for s in NSScreen.screens {
                let f=s.visibleFrame
                present(NSPoint(x:f.maxX-5,y:f.maxY-2))
                try? await Task.sleep(nanoseconds:280000000)
                print("menu:",f,panel.frame)
                check(f.contains(panel.frame) && panel.frame.maxY==f.maxY-8 && panel.frame.height<small,"menu")
            }
            check(item.button?.title=="" && item.button?.image != nil,"icon")
            model.rows=rows(3)
            syncStack()
            check(ball.frame.height==250,"stack of three")
            let first=model.rows[0]
            model.save(first){$0.rings=["每周"];$0.hidden=["每周"];$0.colors["每周"]=3;$0.tag="XY"}
            check(ball.frame.height==250 && model.rings.count==3,"stack growth")
            check(model.rings[0].period=="周" && model.rings[1].period=="5h" && model.rings[0].badge=="XY","ring labels")
            check(model.rings[0].color==palette[3] && model.rings[1].color != palette[3],"per limit color")
            let reopened=Monitor()
            check(reopened.subscription(first).hidden.contains("每周") && reopened.subscription(first).rings.count==1,"saved")
            check(model.subscription(model.rows[1]).hidden.isEmpty,"isolated")
            model.save(first){$0.rings=[]}
            check(ball.frame.height==250,"required selection")
            model.save(first){$0.rings=["5 小时"]}
            check(model.rings[0].period=="5h" && model.rings.count==3,"single selection")
            let ag=Account(service:"Antigravity",name:"ag@example.org",limits:[Limit(label:"Gemini · 每周",percent:88,reset:nil)],stamp:Date())
            model.rows=[first,ag]
            check(model.rings[1].badge=="Gemini","default name")
            model.rename(ag,"工作账号")
            check(model.rings[1].badge=="工作账号" && Monitor().tag(ag)=="工作账号","custom name persists")
            model.save(ag){$0.rings=["Claude / GPT · 5 小时"]}
            check(model.rings[1].badge=="工作账号" && model.rings[0].badge=="XY","no suffix or shared name")
            model.rename(ag,"")
            check(model.rings[1].badge=="Claude/GPT","clear custom name")
            model.settings[ag.id]=nil
            model.rows=rows(2)
            syncStack()
            check(ball.frame.height==180,"stack shrink")
            model.rows=rows(30)
            syncStack()
            check(ball.frame.height<=ball.screen!.visibleFrame.height && model.capacity<30,"stack cap")
            for n in [44.0,62.0,64.0,88.0]{
                model.diameter=n
                check(ball.frame.width==ceil(74*n/64),"diameter")
                check(ball.screen!.visibleFrame.contains(ball.frame),"scaled bounds")
                check(Monitor().diameter==n,"saved diameter")
            }
            model.orbEnabled=false
            check(!ball.isVisible && !Monitor().orbEnabled,"disable and persist")
            model.diameter=48
            restore()
            check(!ball.isVisible,"disabled on layout")
            model.orbEnabled=true
            check(ball.isVisible && Monitor().orbEnabled && ball.frame.width==56,"restored with new size")
            model.diameter=64
            for n in [44.0,64.0,88.0] {
                model.diameter=n
                let area=ball.screen!.visibleFrame
                let visible=min(model.capacity,model.rings.count)
                check(ball.frame.size==DockSizing.size(count:visible,scale:model.scale),"live dock sizing")
                check(area.contains(ball.frame),"resized stack inside screen")
                check(DockSizing.size(count:model.capacity+1,scale:model.scale).height>area.height-16,"pagination fits")
                let single=DockSizing.size(count:1,scale:model.scale)
                for left in [false,true]{
                    let contour=DockContour(left:left,span:0).path(in:CGRect(origin:.zero,size:single))
                    for deg in stride(from:0,to:360,by:5){
                        let angle=Double(deg)*Double.pi/180
                        let pt=CGPoint(x:single.width/2+cos(angle)*n/2,y:single.height/2+sin(angle)*n/2)
                        check(contour.contains(pt),"circle inside shell")
                    }
                }
            }
            let legacy=#"{"menu":{"width":320,"gap":12},"floating":{"width":380,"gap":10},"dock":{"width":106,"ends":64,"gap":30}}"#
            prefs.set(Data(legacy.utf8),forKey:"bubbleSizing")
            let migrated=BubbleSizing.load()
            check(migrated.menu.width==320 && migrated.floating.width==380,"preserve legacy panel sizes")
            model.rows=rows(1)
            syncStack()
            model.sizing.menu=PanelSizing(width:304,gap:6)
            model.sizing.floating=PanelSizing(width:440,gap:22)
            present(NSEvent.mouseLocation)
            try? await Task.sleep(nanoseconds:250_000_000)
            check(panel.frame.width==304,"minimum menu width")
            let shortHeight=panel.frame.height
            model.sizing.menu.gap=22
            try? await Task.sleep(nanoseconds:250_000_000)
            check(panel.frame.height>shortHeight,"vertical spacing")
            model.sizing.menu.width=392
            check(panel.frame.width==392,"menu dynamic width")
            present(nil)
            check(panel.frame.width==440,"floating width independent")
            model.sizing.floating.width=304
            check(panel.frame.width==304,"live floating width")
            check(model.sizing==Monitor().sizing,"saved sizes")
            model.diameter=64
            model.sizing=BubbleSizing()
            print("failures",errors)
            exit(Int32(errors))
        }
    }
}
