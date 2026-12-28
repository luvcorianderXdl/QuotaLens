import Foundation

@main struct UsageRegressionTests {
    static func main() async throws {
        let root=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer{try? FileManager.default.removeItem(at:root)}
        let now=Date()
        let stamp=ISO8601DateFormatter().string(from:now)
        let ms=Int(now.timeIntervalSince1970*1000)
        func write(_ path:String,_ rows:[JSON]) throws {
            let url=root.appendingPathComponent(path)
            try FileManager.default.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true)
            let lines=try rows.map{String(decoding:try JSONSerialization.data(withJSONObject:$0),as:UTF8.self)}
            try lines.joined(separator:"\n").write(to:url,atomically:true,encoding:.utf8)
        }
        let c=Account(service:"Codex",name:"c@example.org",workspace:"test-id")
        let g=Account(service:"Antigravity",name:"a@example.org")
        let other=Account(service:"Antigravity",name:"b@example.org")
        let meta:JSON=["type":"session_meta","payload":["creator_account_id":c.workspace,"account_scoped":true] as JSON]
        let usage:JSON=["input_tokens":240,"cached_input_tokens":120,"output_tokens":22]
        let info:JSON=["last_token_usage":usage,"total_token_usage":["total_tokens":262]]
        let event:JSON=["type":"event_msg","timestamp":stamp,"payload":["type":"token_count","info":info] as JSON]
        try write(".codex/sessions/test.jsonl",[meta,event,event])
        let cascade=UUID().uuidString
        let logs=".gemini/antigravity/brain/"+cascade+"/.system_generated/logs/"
        func step(_ i:Int)->JSON {
            ["source":"MODEL","step_index":i,"created_at":stamp,"input_tokens":200,"output_tokens":12,"cache_read_tokens":300]
        }
        let bookRow:JSON=["cascadeId":cascade,"stepIndex":1,"timestamp":ms,"inputTokens":200,"outputTokens":12,"cacheReadTokens":300,"email":g.name]
        try write(".gemini/antigravity/account_ledgers/book.json",[["calls":["key":bookRow]]])
        try write(logs+"transcript.jsonl",[step(1),step(2),step(2)])
        try write(logs+"transcript_full.jsonl",[step(1),step(2)])
        try write(logs+"chunks/transcript/00000001.jsonl",[step(1),step(2)])
        let store=UsageStore(base:root.path,cache:root.path)
        let accounts=[c,g,other]
        let r=await store.report(accounts:accounts)
        let ant=r.slots(days:1,filter:"Antigravity").map(\.sum).reduce(Counts(),+)
        print("Codex attributed \(r.share(for:c.id,days:1).total)/262, Antigravity today \(ant.total)/1024, calls \(ant.calls)/2")
        guard r.share(for:c.id,days:1).total==262,ant.total==1024,ant.calls==2 else{exit(1)}
        precondition(r.share(for:g.id,days:1).total==512 && r.share(for:other.id,days:1).total==0)
        guard let group=r.unlinked.values.first else{fatalError("missing unassigned group")}
        precondition(r.unlinked.count==1 && group.counts.total==512)
        let map=[group.id:other.id]
        precondition(r.share(for:other.id,days:1,assignments:map).total==512)
        precondition(r.share(for:g.id,days:1,assignments:map).total==512)
        var next=step(3)
        next["email"]=other.name
        try write(logs+"transcript.jsonl",[step(1),step(2),next])
        let refreshed=await store.report(accounts:accounts)
        precondition(refreshed.share(for:other.id,days:1).total==512)
        precondition(refreshed.slots(days:1,filter:"Antigravity").map(\.sum).reduce(Counts(),+).calls==3)
        precondition(UsageOwners(accounts:accounts).resolve(["account_scoped":false,"creator_account_id":c.workspace],service:"Codex",fallback:nil)==nil)
        let pending=r.breakdown(accounts:accounts,hidden:[],assignments:[:],days:1,filter:"全部")
        precondition(pending.pending.total==512 && pending.pending.calls==1 && pending.other.total==0)
        precondition(pending.codex.total==0 && pending.hidden.total==0 && pending.groups.count==1)
        let assigned=r.breakdown(accounts:accounts,hidden:[other.id],assignments:map,days:1,filter:"全部")
        precondition(assigned.hidden.total==512 && assigned.pending.total==0 && assigned.groups.isEmpty)
        let codexOnly=r.breakdown(accounts:accounts,hidden:[c.id],assignments:[:],days:1,filter:"Codex")
        precondition(codexOnly.hidden.total==262 && codexOnly.pending.total==0 && codexOnly.groups.isEmpty)
        let removed=r.breakdown(accounts:[other],hidden:[],assignments:[:],days:1,filter:"全部")
        precondition(removed.codex.total==262 && removed.other.total==512 && removed.pending.total==512)
        let newCascade=UUID().uuidString
        var explicit=step(4)
        explicit["email"]="unlisted@example.org"
        try write(".gemini/antigravity/brain/"+newCascade+"/.system_generated/logs/transcript.jsonl",[explicit])
        let protected=await store.report(accounts:accounts)
        let locked=protected.breakdown(accounts:accounts,hidden:[],assignments:map,days:1,filter:"Antigravity")
        precondition(locked.other.total==512 && locked.pending.total==0 && locked.groups.count==1)
        print("PASS per-provider unassigned totals, hidden, manual, filter and unknown explicit identity")
        print("PASS live append, scoped session, dedup across sources and no guessed ownership")
    }
}
