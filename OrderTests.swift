import SwiftUI

extension App {
    func smoke(){
        Task { @MainActor in
            let key="test."+UUID().uuidString
            model.rosterKey=key
            model.sizing=BubbleSizing()
            model.orbEnabled=true
            model.settings=[:]
            model.updated=Date()
            let accounts=["Codex","Antigravity","Codex","Antigravity"].enumerated().map{i,service in
                let labels=i%2==0 ? codexWindows:agWindows
                let folder=i%2==0 ? support+"/Logins/":agyRoot
                return Account(service:service,name:["dev","studio","research","personal"][i]+"@example.com",plan:i==0 ? "Plus":"Pro",limits:labels.enumerated().map{Limit(label:$0.element,percent:Double(90-$0.offset*12-i*5),reset:nil)},stamp:Date(),source:folder+UUID().uuidString)
            }
            let ids=accounts.map(\.id)
            model.rows=accounts
            for (i,a) in accounts.enumerated(){
                model.settings[a.id]=Subscription(rings:[model.preferredRing(a)],tint:[0,1,2,5][i],tag:["开发","工作","测试","个人"][i])
            }
            model.hide(accounts[2])
            model.moveAccount(ids[3],in:[ids[1],ids[3]],to:0)
            precondition(model.rows.map(\.id)==[ids[0],ids[3],ids[2],ids[1]])
            model.moveAccount(ids[1],in:[ids[3],ids[1]],to:0)
            precondition(model.rows.map(\.id)==ids)
            model.moveAccount(ids[2],in:ids,to:0)
            precondition(model.rows.map(\.id)==ids)
            print("PASS filtered reorder and hidden slots")
            syncStack()
            model.left=false
            @MainActor func mouse(_ type:NSEvent.EventType,_ y:CGFloat){
                let event=NSEvent.mouseEvent(with:type,location:NSPoint(x:23,y:panel.frame.height-y),modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:panel.windowNumber,context:nil,eventNumber:1,clickCount:1,pressure:1)!
                NSApp.sendEvent(event)
            }
            @MainActor func snap(_ title:String){
                guard CommandLine.arguments.count>1 else{return}
                let v=panel.contentView!
                let rep=v.bitmapImageRepForCachingDisplay(in:v.bounds)!
                v.cacheDisplay(in:v.bounds,to:rep)
                try! rep.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:CommandLine.arguments[1]+"/"+title+".png"))
            }
            present(NSEvent.mouseLocation)
            try? await Task.sleep(nanoseconds:500_000_000)
            snap("start")
            mouse(.leftMouseDown,143)
            for y in stride(from:148,through:455,by:12){
                mouse(.leftMouseDragged,CGFloat(y))
                try? await Task.sleep(nanoseconds:14_000_000)
            }
            var changed=accounts
            changed[0].limits[0]=Limit(label:codexWindows[0],percent:55,reset:nil)
            model.applyRefresh(ConnectionResult(rows:changed.reversed()))
            try? await Task.sleep(nanoseconds:200_000_000)
            snap("drag")
            mouse(.leftMouseUp,450)
            try? await Task.sleep(nanoseconds:400_000_000)
            snap("end")
            let expected=[ids[1],ids[0],ids[2],ids[3]]
            let saved=ManualRoster.load(prefs.data(forKey:key))
            prefs.removeObject(forKey:key)
            print("result",model.rows.map{ids.firstIndex(of:$0.id)!})
            guard model.rows.map(\.id)==expected,model.rings.map({$0.account.id})==[ids[1],ids[0],ids[3]],model.rows[1].limits[0].percent==55,saved.accounts.map(\.id)==expected,saved.hidden==[ids[2]] else{print("FAIL drag");exit(1)}
            print("PASS actual drag with refresh, rings and saved order")
            model.rows=(0..<30).map{i in
                var account=accounts[0]
                account.workspace="space-\(i)"
                return account
            }
            let original=model.rows[0].id
            present(nil)
            try? await Task.sleep(nanoseconds:500_000_000)
            let edge=panel.frame.height-54
            mouse(.leftMouseDown,143)
            for y in stride(from:150.0,to:edge,by:42){
                mouse(.leftMouseDragged,y)
                try? await Task.sleep(nanoseconds:10_000_000)
            }
            mouse(.leftMouseDragged,edge)
            try? await Task.sleep(nanoseconds:1_400_000_000)
            mouse(.leftMouseUp,edge)
            let i=model.rows.firstIndex(where:{$0.id==original}) ?? -1
            print("edge drop at",i)
            prefs.removeObject(forKey:key)
            guard i>Int((edge-110)/150) else{print("FAIL edge scroll");exit(1)}
            print("PASS edge scroll in floating panel")
            exit(0)
        }
    }
}
