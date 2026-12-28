import SwiftUI
extension App{
    func smoke(){
        Task { @MainActor in
            let fm=FileManager.default
            let base=realpath(fm.temporaryDirectory.path,nil)!
            let root=URL(fileURLWithPath:String(cString:base)).appendingPathComponent(UUID().uuidString)
            free(base)
            let ledger=root.appendingPathComponent(".gemini/antigravity/account_ledgers")
            try! fm.createDirectory(at:ledger,withIntermediateDirectories:true)
            let logs=root.appendingPathComponent(".gemini/antigravity/brain/"+UUID().uuidString+"/.system_generated/logs")
            try! fm.createDirectory(at:logs,withIntermediateDirectories:true)
            let entry:JSON=["source":"MODEL","model":"gpt-test","step_index":3,"created_at":ISO8601DateFormatter().string(from:Date()),"input_tokens":1_230_000,"output_tokens":40000]
            try! JSONSerialization.data(withJSONObject:entry).write(to:logs.appendingPathComponent("transcript.jsonl"))
            let store=UsageStore(base:root.path,cache:root.path)
            let now=Date()
            let a=Account(service:"Antigravity",name:"studio@example.com",plan:"Pro",stamp:now)
            let b=Account(service:"Antigravity",name:"dev@example.com",plan:"Pro",stamp:now)
            var entries=JSON()
            for i in 0..<14 {
                let stamp=Int((now.timeIntervalSince1970-Double(i*86400))*1000)
                entries[String(i)]=["model":i%2==0 ? "gemini-test":"claude-test","cacheReadTokens":(i%3+1)*290000,"email":i%2==0 ? a.name:b.name,"timestamp":stamp,"inputTokens":(i%4+2)*1_230_000,"outputTokens":40000] as JSON
            }
            try! JSONSerialization.data(withJSONObject:["calls":entries]).write(to:ledger.appendingPathComponent("book.json"))
            model.rows=[a,b]
            model.rename(a,"工作")
            model.rename(b,"个人")
            let host=NSHostingView(rootView:Statistics(model:model,store:store).frame(width:320).fixedSize(horizontal:false,vertical:true).padding(.vertical,12).background(panelSurface))
            panel.contentView=host
            panel.setFrame(NSRect(x:30,y:20,width:320,height:1050),display:true)
            panel.orderFrontRegardless()
            try? await Task.sleep(nanoseconds:1_500_000_000)
            panel.setContentSize(host.fittingSize)
            try? await Task.sleep(nanoseconds:300_000_000)
            let rep=host.bitmapImageRepForCachingDisplay(in:host.bounds)!
            host.cacheDisplay(in:host.bounds,to:rep)
            try! rep.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:CommandLine.arguments[1]))
            print("Statistics rendered",host.bounds)
            precondition(host.bounds.width<=325 && host.bounds.height>700)
            try? fm.removeItem(at:root)
            exit(0)
        }
    }
}
