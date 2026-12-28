import SwiftUI
@main struct UsageSummaryTests {
    static func main() async throws {
        let fm=FileManager.default
        let base=realpath(fm.temporaryDirectory.path,nil)!
        defer{free(base)}
        let root=URL(fileURLWithPath:String(cString:base)).appendingPathComponent(UUID().uuidString)
        let session=root.appendingPathComponent(".codex/sessions")
        let ledger=root.appendingPathComponent(".gemini/antigravity/account_ledgers")
        defer{try? fm.removeItem(at:root)}
        for dir in [session,ledger]{try fm.createDirectory(at:dir,withIntermediateDirectories:true)}
        let now=Date()
        let c=Account(service:"Codex",name:"dev@example.org",workspace:"dev-workspace",stamp:now)
        let g=Account(service:"Antigravity",name:"work@example.org",stamp:now)
        let date=ISO8601DateFormatter().string(from:now)
        let line=#"{"type":"event_msg","timestamp":"\#(date)","payload":{"type":"token_count","info":{"total_token_usage":{"total_tokens":987},"last_token_usage":{"input_tokens":820,"cached_input_tokens":240,"output_tokens":167}}}}"#
        let header=#"{"type":"session_meta","payload":{"account_id":"dev-workspace"}}"#
        try [header,line,line].joined(separator:"\n").write(to:session.appendingPathComponent("log.jsonl"),atomically:true,encoding:.utf8)
        let clock=Int(now.timeIntervalSince1970*1000)
        let book:JSON=["calls":["a":["email":g.name,"timestamp":clock,"inputTokens":750,"outputTokens":40] as JSON,
                               "b":["timestamp":clock,"inputTokens":33,"outputTokens":1] as JSON]]
        try JSONSerialization.data(withJSONObject:book).write(to:ledger.appendingPathComponent("log.json"))
        let store=UsageStore(base:root.path,cache:root.path)
        let r=await store.report(accounts:[c,g])
        precondition(r.share(for:c.id,days:7).total==987)
        precondition(r.share(for:g.id,days:7).total==790)
        precondition(r.slots(days:30,filter:"全部").reduce(0){$0+$1.sum.total}==987+790+34)
        let removed=await store.report(accounts:[g])
        precondition(removed.attributed[c.id]==nil)
        var cal=Calendar(identifier:.iso8601)
        cal.timeZone = .current
        let wednesday=cal.date(from:DateComponents(year:2026,month:8,day:12,hour:10))!
        let previous=cal.date(byAdding:.day,value:-7,to:wednesday)!
        let weeks=UsageReport(codex:[wednesday:Counts(input:140),previous:Counts(input:70),previous+3600:Counts(input:210)],stamp:wednesday).weeks(filter:"Codex")
        precondition(weeks.current.total==140 && weeks.previous.total==70 && weeks.sevenDays.total==140)
        precondition(usageText(1_000_000_000)=="1000.00M" && usageText(1_200_000_000)=="1.20B")
        print("PASS fixture log attribution, unattributed totals, dedup, same weekday & hour, rolling average, M/B")
    }
}
