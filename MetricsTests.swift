import Foundation
@main struct MetricsTests {
    static func main() async throws {
        let fm=FileManager.default
        let root=fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer{try? fm.removeItem(at:root)}
        let now=Date()
        let stamp=ISO8601DateFormatter().string(from:now)
        let a=Account(service:"Antigravity",name:"one@example.com")
        let b=Account(service:"Antigravity",name:"two@example.com")
        func write(_ path:String,_ rows:[JSON])throws{
            let dst=root.appendingPathComponent(path)
            try fm.createDirectory(at:dst.deletingLastPathComponent(),withIntermediateDirectories:true)
            try rows.map{String(decoding:try JSONSerialization.data(withJSONObject:$0),as:UTF8.self)}.joined(separator:"\n").write(to:dst,atomically:true,encoding:.utf8)
        }
        let info:JSON=["last_token_usage":["input_tokens":100,"cached_input_tokens":40,"output_tokens":2],"total_token_usage":["total_tokens":102]]
        try write(".codex/sessions/a.jsonl",[["type":"turn_context","payload":["model":"gpt-test"]],["type":"event_msg","timestamp":stamp,"payload":["type":"token_count","info":info] as JSON]])
        let path=".gemini/antigravity-cli/brain/"+UUID().uuidString+"/.system_generated/logs/"
        let row:JSON=["step_index":1,"model":"gemini","source":"MODEL","created_at":stamp,"input_tokens":8,"output_tokens":2]
        var full=row
        full["accountEmail"]=a.name
        try write(path+"transcript.jsonl",[row])
        try write(path+"transcript_full.jsonl",[full])
        let known:JSON=["model":"claude","accountScopeKey":"A","created_at":stamp,"inputTokens":12,"email":b.name]
        var other=known
        other["email"]=nil
        try write(".gemini/antigravity/account_ledgers/a.json",[["calls":["known":known,"other":other]]])
        let store=UsageStore(base:root.path,cache:root.path)
        let report=await store.report(accounts:[a,b])
        let models=report.byModel(days:1,filter:"全部")
        precondition(models["GPT"]?.total==102 && models["GPT"]?.cacheShare==0.4)
        precondition(models["Gemini"]?.total==10 && models["Claude"]?.total==24)
        precondition(report.share(for:a.id,days:1).total==10 && report.share(for:b.id,days:1).total==24)
        let ag=report.byModel(days:30,filter:"Antigravity")
        precondition(ag["GPT"]==nil && ag.values.reduce(Counts(),+).calls==3)
        var conflict=full
        conflict["email"]=b.name
        conflict["accountEmail"]=nil
        try write(path+"chunks/transcript/part.jsonl",[conflict])
        let mixed=await store.report(accounts:[a,b])
        precondition(mixed.share(for:a.id,days:1).total==0 && mixed.unlinked.isEmpty)
        let groups=["a","b","c"].map{UsageGroup(id:$0,start:now,end:now)}
        var assigned=["a":"prior"]
        let day=DailyAttribution.options(groups,assigned:assigned)
        precondition(day.count==1)
        let changes=day[0].applying("new",to:&assigned)
        precondition(changes.count==2 && assigned["a"]=="prior" && assigned["c"]=="new")
        let prior=Calendar.current.date(byAdding:.day,value:-8,to:now)!
        let hours=UsageReport(codex:[prior:Counts(input:80,calls:3),now:Counts(input:120,calls:1)],stamp:now)
        precondition(hours.ranked(days:30,filter:"全部",weekly:false,calls:false).first?.counts.total==120)
        precondition(hours.ranked(days:30,filter:"全部",weekly:true,calls:true).first?.counts.calls==3)
        print("PASS model source, cache fraction, CLI logs, scope, conflict protection, batch, ranking")
    }
}
