import SwiftUI

struct Counts:Codable,Equatable {
    var input=0, cache=0, output=0, calls=0
    var total:Int{input+cache+output}
    static func -(l:Self,r:Self)->Self{Counts(input:l.input-r.input,cache:l.cache-r.cache,output:l.output-r.output,calls:l.calls-r.calls)}
    static func +(l:Self,r:Self)->Self{Counts(input:l.input+r.input,cache:l.cache+r.cache,output:l.output+r.output,calls:l.calls+r.calls)}
}
struct UsageGroup:Identifiable {
    let id:String
    var start:Date
    var end:Date
    var counts=Counts()
}

struct UsageReport {
    var unlinked=[String:UsageGroup]()
    var codex=[Date:Counts]()
    var google=[Date:Counts]()
    var attributed=[String:[Date:Counts]]()
    var modelHours=[String:[String:[Date:Counts]]]()
    var partial=false
    var stamp=Date()
}
private func number(_ value:Any?)->Int{(value as? Int) ?? Int(value as? String ?? "") ?? 0}
private struct CacheEntry:Codable {
    var revision:String
    var hours:[Date:Counts]
    var assigned:[String:[Date:Counts]]? = nil
    var models:[String:[Date:Counts]]? = nil
}

// Shared session directories can outlive a login. Never infer the account from the
// current login, service name or from the number of visible subscriptions.
struct UsageOwners {
    var accounts:[Account]
    static func email(_ metadata:JSON)->String?{
        for key in ["email","account_email","accountEmail"] {
            if let email=(metadata[key] as? String)?.trimmingCharacters(in:.whitespacesAndNewlines),!email.isEmpty{return email}
        }
        if let address=(metadata["account"] as? JSON)?["email"] as? String,address.contains("@") {return address}
        if let address=metadata["accountScopeKey"] as? String,address.range(of:#"^[^ @:]+@[^ @:]+$"#,options:.regularExpression) != nil{return address}
        return nil
    }
    func resolve(_ metadata:JSON,service:String,fallback:String?)->String?{
        let email=Self.email(metadata)
        // A creator is evidence of the active account only for account-scoped sessions.
        let creator=metadata["account_scoped"] as? Bool == true ? metadata["creator_account_id"] as? String:nil
        let explicit=(metadata["account_id"] ?? metadata["accountId"] ?? metadata["workspace_id"]) as? String
        let workspace=explicit ?? creator
        let hasWorkspace=service=="Codex" && !(workspace ?? "").isEmpty
        let hasEmail = !(email ?? "").isEmpty
        guard hasEmail || hasWorkspace else{return fallback}
        let matches=accounts.filter{a in
            a.service==service && (!hasEmail || a.name.lowercased()==email?.lowercased()) && (!hasWorkspace || a.workspace==workspace)
        }
        return matches.count==1 ? matches[0].id:nil
    }
    var key:String{hashID(accounts.map{$0.id+$0.source}.sorted().joined(separator:";"))}
}
actor UsageStore {
    static let shared=UsageStore()
    private let iso=ISO8601DateFormatter()
    private let precise:ISO8601DateFormatter={
        let f=ISO8601DateFormatter()
        f.formatOptions=[.withInternetDateTime,.withFractionalSeconds]
        return f
    }()
    private let fm=FileManager.default
    private var codexFiles=[String:CacheEntry]()
    private let file:URL
    private let defaultCodex:String
    private let defaultGoogle:String
    init(base:String=home,cache:String=support){
        file=URL(fileURLWithPath:cache+"/usage-v1.json")
        defaultCodex=base+"/.codex"
        defaultGoogle=base
    }
    private var sessions=[String:CacheEntry]()
    private func parse(_ v:Any?)->Date? {
        guard let s=v as? String else{return nil}
        return precise.date(from:s) ?? iso.date(from:s)
    }
    private func add(_ c:Counts,_ t:Date,to hours:inout [Date:Counts]){
        guard c.total>0 else{return}
        let hour=Calendar.current.dateInterval(of:.hour,for:t)?.start ?? t
        hours[hour]=(hours[hour] ?? Counts())+c
    }
    private func merge(_ source:[Date:Counts],into destination:inout [Date:Counts],since:Date){
        for (t,c) in source where t>=since{destination[t]=(destination[t] ?? Counts())+c}
    }
    private func scan(_ path:String,rev:String,owners:UsageOwners,folderID:String?)->CacheEntry? {
        var sessionOwner=folderID
        var contextModel:String?
        var models=[String:[Date:Counts]]()
        var assigned=[String:[Date:Counts]]()
        guard let fp=fopen(path,"r") else{return nil}
        var line:UnsafeMutablePointer<CChar>?
        var capacity=0,previous=0
        defer{fclose(fp);free(line)}
        var hours=[Date:Counts]()
        while true{
            let n=getline(&line,&capacity,fp)
            guard n>0,let ptr=line else{break}
            if strstr(ptr,"session_meta") != nil,
               let row=try? JSONSerialization.jsonObject(with:Data(bytes:ptr,count:n)) as? JSON,
               row["type"] as? String=="session_meta",let meta=row["payload"] as? JSON {
                contextModel=meta["model"] as? String
                sessionOwner=owners.resolve(meta,service:"Codex",fallback:folderID)
                continue
            }
            if strstr(ptr,"\"turn_context\"") != nil,
               let row=try? JSONSerialization.jsonObject(with:Data(bytes:ptr,count:n)) as? JSON,
               row["type"] as? String=="turn_context" {
                contextModel=(row["payload"] as? JSON)?["model"] as? String
                continue
            }
            guard strstr(ptr,"\"token_count\"") != nil else{continue}
            autoreleasepool{
                guard let row=try? JSONSerialization.jsonObject(with:Data(bytes:ptr,count:n)) as? JSON,
                      row["type"] as? String=="event_msg",let p=row["payload"] as? JSON,p["type"] as? String=="token_count",
                      let info=p["info"] as? JSON,let usage=info["last_token_usage"] as? JSON,let time=parse(row["timestamp"]) else{return}
                let total=number((info["total_token_usage"] as? JSON)?["total_tokens"])
                if total>0 && previous==total{return}
                previous=total
                let input=number(usage["input_tokens"])
                let cache=min(input,number(usage["cached_input_tokens"]))
                let counts=Counts(input:input-cache,cache:cache,output:number(usage["output_tokens"]),calls:1)
                add(counts,time,to:&hours)
                let model=usageFamily([usage["model"],info["model"],p["model"],contextModel])
                add(counts,time,to:&models[model,default:[:]])
                let owner=owners.resolve(p,service:"Codex",fallback:sessionOwner)
                if let id=owners.resolve(info,service:"Codex",fallback:owner){
                    add(counts,time,to:&assigned[id,default:[:]])
                }
            }
        }
        return CacheEntry(revision:rev,hours:hours,assigned:assigned,models:models)
    }
    private func codex(_ since:Date,_ report:inout UsageReport,owners:UsageOwners){
        var seen=Set<String>()
        let key=owners.key
        var roots:[(String,String?)]=[(defaultCodex,nil)]
        for a in owners.accounts where a.service=="Codex" && managedHome(a.source){roots.append((a.source,a.id))}
        for (base,owner) in roots {
          for root in [base+"/sessions",base+"/archived_sessions"]{
            guard let files=fm.enumerator(atPath:root) else{continue}
            for case let name as String in files where name.hasSuffix(".jsonl"){
                let path=root+"/"+name
                guard let attrs=try? fm.attributesOfItem(atPath:path),let m=attrs[.modificationDate] as? Date,m>=since,
                      seen.insert((name as NSString).lastPathComponent).inserted else{continue}
                let rev=String(m.timeIntervalSince1970)+key
                if codexFiles[path]?.revision != rev {
                    guard let entry=scan(path,rev:rev,owners:owners,folderID:owner) else{report.partial=true;continue}
                    codexFiles[path]=entry
                }
                guard let entry=codexFiles[path] else{continue}
                merge(entry.hours,into:&report.codex,since:since)
                for (name,table) in entry.models ?? [:] {merge(table,into:&report.modelHours["Codex",default:[:]][name,default:[:]],since:since)}
                for (id,table) in entry.assigned ?? [:]{merge(table,into:&report.attributed[id,default:[:]],since:since)}
              }
            }
        }
    }
    // The same Antigravity model step can appear in a ledger, a transcript,
    // a full transcript and rotated files. Use the cascade + step as its identity.
    private struct Step:Hashable{
        let conversation:String
        let index:Int
    }
    private struct AgRecord {
        let key:Step
        let date:Date
        let counts:Counts
        var owner:String?
        var family:String
        // Explicit metadata for an unlisted account must never become a manual assignment.
        var hasIdentity:Bool
        mutating func combine(_ other:AgRecord){
            // Keep the first (ledger) counts, enrich only the same cascade and step.
            if family=="未识别" {family=other.family}
            if hasIdentity && other.hasIdentity {
                if owner != other.owner {owner=nil}
            }else if other.hasIdentity {
                owner=other.owner
                hasIdentity=true
            }else if !hasIdentity,let incoming=other.owner {
                if let prior=owner,prior != incoming {owner=nil;hasIdentity=true}
                else {owner=incoming}
            }
        }
    }
    private struct TranscriptCache {
        let revision:String
        let rows:[AgRecord]
    }
    private var transcriptCache=[String:TranscriptCache]()
    private func transcript(_ path:String,cascade:String,folderID:String?,owners:UsageOwners,revision:String)->[AgRecord]?{
        if let hit=transcriptCache[path],hit.revision==revision{return hit.rows}
        guard let fp=fopen(path,"r") else{return nil}
        var buf:UnsafeMutablePointer<CChar>?,size=0
        defer{free(buf);fclose(fp)}
        var rows=[AgRecord]()
        while true{
            let n=getline(&buf,&size,fp)
            guard n>0,let ptr=buf else{break}
            guard strstr(ptr,"\"step_index\"") != nil,
                  strstr(ptr,"\"input_tokens\"") != nil || strstr(ptr,"\"output_tokens\"") != nil else{continue}
            autoreleasepool{
                guard let obj=try? JSONSerialization.jsonObject(with:Data(bytes:ptr,count:n)) as? JSON,
                      let index=obj["step_index"] as? Int,index>=0,
                      let t=parse(obj["created_at"]),obj["source"] as? String=="MODEL" else{return}
                let counts=Counts(input:number(obj["input_tokens"]),cache:number(obj["cache_read_tokens"]),output:number(obj["output_tokens"]),calls:1)
                guard counts.total>0 else{return}
                let id=owners.resolve(obj,service:"Antigravity",fallback:folderID)
                rows.append(AgRecord(key:Step(conversation:cascade,index:index),date:t,counts:counts,owner:id,family:usageFamily([obj["model"],obj["model_id"]]),hasIdentity:UsageOwners.email(obj) != nil))
            }
        }
        guard ferror(fp)==0 else{return nil}
        transcriptCache[path]=TranscriptCache(revision:revision,rows:rows)
        return rows
    }
    private func antigravity(_ since:Date,_ report:inout UsageReport,owners:UsageOwners)->([String:Int],Set<String>){
        var roots:[(String,String?)]=[(defaultGoogle,nil)]
        for a in owners.accounts where a.service=="Antigravity" && managedAgy(a.source) && linkedIdentity(a.source)==hashID(a.name) {
            roots.append((a.source,a.id))
        }
        roots=roots.flatMap{base,owner in ["antigravity","antigravity-cli"].map{(base+"/.gemini/"+$0,owner)}}
        var calls=Set<String>(),through=[String:Int](),parsed=Set<String>()
        var steps=[Step:AgRecord]()
        var paths=Set<String>()
        let signature=owners.key
        for (base,owner) in roots {
            let root=base+"/account_ledgers"
            guard let files=fm.enumerator(atPath:root) else{continue}
            for case let name as String in files where name.hasSuffix(".json"){
                let book=read(root+"/"+name)
                guard let rows=book["calls"] as? JSON else{continue}
                let idForBook=owners.resolve(book,service:"Antigravity",fallback:owner)
                // A scope is usable only when it has a single explicit email in this ledger.
                var scopes=[String:Set<String>]()
                for case let item as JSON in rows.values {
                    guard let scope=item["accountScopeKey"] as? String,!scope.isEmpty,
                          !["unattributed","unknown","default","shared","anonymous","unassigned","none"].contains(scope.lowercased()),
                          let email=UsageOwners.email(item) else{continue}
                    scopes[scope,default:[]].insert(email.lowercased())
                }
                for (id,v) in rows {
                    guard let row=v as? JSON else{continue}
                    let seconds=Double(number(row["timestamp"]))
                    let t:Date
                    if seconds>0 {t=Date(timeIntervalSince1970:seconds>1e11 ? seconds/1000:seconds)}
                    else if let date=parse(row["created_at"]){t=date}else{continue}
                    guard t>=since else{continue}
                    let c=Counts(input:number(row["inputTokens"]),cache:number(row["cacheReadTokens"] ?? row["cacheTokens"]),output:number(row["outputTokens"]),calls:1)
                    guard c.total>0,calls.insert(id).inserted else{continue}
                    var meta=row
                    if UsageOwners.email(row)==nil,let scope=row["accountScopeKey"] as? String,
                       let matches=scopes[scope],matches.count==1 {meta["email"]=matches.first}
                    let key=owners.resolve(meta,service:"Antigravity",fallback:idForBook)
                    let identified=UsageOwners.email(meta) != nil || UsageOwners.email(book) != nil
                    let family=usageFamily([row["modelExactId"],row["model"],row["modelKey"],row["modelLabel"]])
                    if let cascade=row["cascadeId"] as? String,!cascade.isEmpty,let idx=row["stepIndex"] as? Int,idx>=0 {
                        let hash=hashID(cascade.lowercased())
                        let k=Step(conversation:hash,index:idx)
                        through[hash]=max(through[hash] ?? -1,idx)
                        let record=AgRecord(key:k,date:t,counts:c,owner:key,family:family,hasIdentity:identified)
                        if steps[k] != nil {steps[k]?.combine(record)}else{steps[k]=record}
                    }else{
                        add(c,t,to:&report.google)
                        add(c,t,to:&report.modelHours["Antigravity",default:[:]][family,default:[:]])
                        if let key {add(c,t,to:&report.attributed[key,default:[:]])}
                    }
                }
            }
        }
        for (base,owner) in roots{
            let root=base+"/brain"
            guard let folders=try? fm.contentsOfDirectory(atPath:root) else{continue}
            for folder in folders where UUID(uuidString:folder) != nil {
                let hash=hashID(folder.lowercased())
                let logs=root+"/"+folder+"/.system_generated/logs"
                let main=logs+"/transcript.jsonl"
                // Some releases write identity or model fields only in the full log.
                var files=[main,logs+"/transcript_full.jsonl"]
                for subdir in ["transcript","transcript_full"]{
                    let dir=logs+"/chunks/"+subdir
                    files += ((try? fm.contentsOfDirectory(atPath:dir)) ?? []).filter{$0.hasSuffix(".jsonl")}.sorted().map{dir+"/"+$0}
                }
                for path in files{
                    guard let attrs=try? fm.attributesOfItem(atPath:path),let m=attrs[.modificationDate] as? Date,m>=since,
                          attrs[.type] as? FileAttributeType == .typeRegular else{continue}
                    paths.insert(path)
                    let rev=String(m.timeIntervalSince1970)+":"+String(attrs[.size] as? Int ?? 0)+signature
                    guard let entries=transcript(path,cascade:hash,folderID:owner,owners:owners,revision:rev) else{report.partial=true;continue}
                    for row in entries where row.date>=since {
                        parsed.insert(hash)
                        if steps[row.key] != nil {
                            steps[row.key]?.combine(row)
                        }else{steps[row.key]=row}
                    }
                }
            }
        }
        transcriptCache=transcriptCache.filter{paths.contains($0.key)}
        for row in steps.values{
            add(row.counts,row.date,to:&report.google)
            add(row.counts,row.date,to:&report.modelHours["Antigravity",default:[:]][row.family,default:[:]])
            if let id=row.owner{
                add(row.counts,row.date,to:&report.attributed[id,default:[:]])
            }else if !row.hasIdentity{
                let day=Calendar.current.startOfDay(for:row.date)
                let key=String(Int(day.timeIntervalSince1970))+"."+row.key.conversation
                var group=report.unlinked[key] ?? UsageGroup(id:key,start:row.date,end:row.date)
                group.start=min(group.start,row.date)
                group.end=max(group.end,row.date)
                group.counts=group.counts+row.counts
                report.unlinked[key]=group
            }
        }
        return (through,parsed)
    }
    private var stopped=false
    func finish(){stopped=true}
    func report(accounts:[Account]=[]) async ->UsageReport {
        if stopped{return UsageReport(partial:true)}
        let cal=Calendar.current
        let since=cal.date(byAdding:.day,value:-29,to:cal.startOfDay(for:Date()))!
        var r=UsageReport()
        let owners=UsageOwners(accounts:accounts)
        codex(since,&r,owners:owners)
        let (through,parsed)=antigravity(since,&r,owners:owners)
        if sessions.isEmpty,let bytes=try? Data(contentsOf:file),let saved=try? JSONDecoder().decode([String:CacheEntry].self,from:bytes){sessions=saved}
        for (id,entry) in sessions {
            // Old usage-v1 entries already cover the transcript tail. Never add them twice.
            if parsed.contains(id){continue}
            let offset=(through[id] ?? -1)+1
            if entry.revision.split(separator:"-").dropFirst().first != Substring(String(offset)) {sessions[id]=nil;r.partial=true;continue}
            let recent=entry.hours.filter{$0.key>=since}
            if recent.isEmpty{sessions[id]=nil;continue}
            sessions[id]?.hours=recent
            merge(recent,into:&r.google,since:since)
            merge(recent,into:&r.modelHours["Antigravity",default:[:]]["未识别",default:[:]],since:since)
        }
        try? fm.createDirectory(at:file.deletingLastPathComponent(),withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        try? JSONEncoder().encode(sessions).write(to:file,options:.atomic)
        r.stamp=Date()
        return r
    }
}

struct Slot:Identifiable {
    let id:Int
    let date:Date
    var c=Counts(),a=Counts()
    var sum:Counts{c+a}
}
extension UsageReport {
    func slots(days:Int,filter:String)->[Slot]{
        let cal=Calendar.current
        let today=cal.startOfDay(for:stamp)
        let from=cal.date(byAdding:.day,value:1-days,to:today)!
        let until=cal.date(byAdding:.day,value:1,to:today)!
        let unit:Calendar.Component=days==1 ? .hour:.day
        let n=cal.dateComponents([unit],from:from,to:until).value(for:unit) ?? days
        var slots=(0..<n).map{Slot(id:$0,date:cal.date(byAdding:unit,value:$0,to:from)!)}
        for (i,table) in [codex,google].enumerated(){
            if (i==0 && filter=="Antigravity") || (i==1 && filter=="Codex"){continue}
            for (t,c) in table where t>=from && t<until{
                guard let idx=cal.dateComponents([unit],from:from,to:t).value(for:unit),slots.indices.contains(idx) else{continue}
                if i==0 {slots[idx].c=slots[idx].c+c}else{slots[idx].a=slots[idx].a+c}
            }
        }
        return slots
    }
}
func usageText(_ value:Int,calls:Bool=false)->String {
    if calls {return value.formatted()}
    if value>1_000_000_000 {return String(format:"%.2fB",Double(value)/1e9)}
    if value>0 && value<10_000 {return "<0.01M"}
    return String(format:"%.2fM",Double(value)/1e6)
}
struct UsageBars:View {
    let slots:[Slot]
    let calls:Bool
    let hourly:Bool
    @State var over:Int?
    func value(_ c:Counts)->Int{calls ? c.calls:c.total}
    var peak:Int{max(1,slots.map{value($0.sum)}.max() ?? 0)}
    func column(_ s:Slot)->some View{
        let scale=CGFloat(120)/CGFloat(peak)
        return VStack(spacing:0){
            Spacer(minLength:0)
            VStack(spacing:0){
            Rectangle().fill(violet.gradient).frame(height:scale*CGFloat(value(s.a)))
            Rectangle().fill(mint.gradient).frame(height:scale*CGFloat(value(s.c)))
            }.clipShape(UnevenRoundedRectangle(topLeadingRadius:slots.count>10 ? 2:5,topTrailingRadius:slots.count>10 ? 2:5))
        }.frame(maxWidth:.infinity)
         .background(over==s.id ? Color.primary.opacity(0.08):.clear)
         .contentShape(Rectangle()).onHover{active in if active{over=s.id}else if over==s.id{over=nil}}
    }
    var body:some View{
        VStack(spacing:7){
            HStack{
                if let i=over,slots.indices.contains(i) {
                    let s=slots[i]
                    Text(timeText(s.date,hourly ? "HH:00":"M/d"))
                    Text("C "+usageText(value(s.c),calls:calls)).foregroundStyle(mint)
                    Text("A "+usageText(value(s.a),calls:calls)).foregroundStyle(violet)
                }else{Text("峰值  "+usageText(peak,calls:calls));Spacer();Text(hourly ? "按小时":"按天")}
            }.font(.caption).monospacedDigit().foregroundStyle(.secondary).frame(height:16)
            ZStack{
                VStack(spacing:0){Divider();Spacer();Divider();Spacer();Divider()}
                HStack(alignment:.bottom,spacing:slots.count>10 ? 3:9){ForEach(slots){s in column(s)}}
            }.frame(height:120)
            HStack(spacing:0){
                let indices=slots.count==7 ? Array(0..<7):[0,slots.count/4,slots.count/2,slots.count*3/4,slots.count-1]
                ForEach(indices,id:\.self){i in
                    if i>0 {Spacer(minLength:1)}
                    Text(timeText(slots[i].date,hourly ? "HH时":"M/d"))
                }
            }.font(.system(size:10)).foregroundStyle(.secondary)
        }
    }
}
struct Statistics:View{
    @ObservedObject var model:Monitor
    var store=UsageStore.shared
    @State var days=7
    @State var filter="全部"
    @State var calls=false
    @State var data:UsageReport?
    @State var loading=false
    @State private var reload=0
    var accounts:[Account]{model.visible.filter{filter=="全部" || $0.service==filter}}
    func metric(_ label:String,_ value:Int,_ ink:Color = .primary,isCount:Bool=false,missing:Bool=false)->some View{
        VStack(alignment:.leading,spacing:5){
            Text(label).font(.caption).foregroundStyle(ink == .primary ? Color.secondary:ink)
            Text(missing ? "—":usageText(value,calls:isCount)).lineLimit(1).minimumScaleFactor(0.75).font(.system(size:16,weight:.semibold,design:.rounded)).foregroundStyle(ink).monospacedDigit().help(missing ? "暂无记录":value.formatted())
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
    func summary(_ r:UsageReport)->some View {
        let series=r.slots(days:days,filter:filter)
        let c=series.map{$0.c}.reduce(Counts(),+)
        let a=series.map{$0.a}.reduce(Counts(),+)
        let total=c+a
        return VStack(spacing:14){
            HStack{
                VStack(alignment:.leading,spacing:3){
                    Text(calls ? "模型调用次数":"总 Token · 含缓存读取").font(.caption).foregroundStyle(.secondary)
                    Text(total.calls==0 ? "—":usageText(calls ? total.calls:total.total,calls:calls)).font(.system(size:23,weight:.bold,design:.rounded)).minimumScaleFactor(0.7).lineLimit(1)
                }
                Spacer()
                Picker("",selection:$calls){Text("Token").tag(false);Text("次数").tag(true)}.labelsHidden().pickerStyle(.segmented).frame(width:119)
            }
            if total.calls>0{
                UsageBars(slots:series,calls:calls,hourly:days==1)
            }else{Text("此时段没有可用记录").foregroundStyle(.secondary).frame(height:120)}
            HStack{
                if filter != "Antigravity"{metric("● Codex",calls ? c.calls:c.total,mint,isCount:calls,missing:c.calls==0)}
                if filter != "Codex"{metric("● Antigravity",calls ? a.calls:a.total,violet,isCount:calls,missing:a.calls==0)}
                metric(calls ? "总 Token":"调用次数",calls ? total.total:total.calls,isCount:!calls,missing:total.calls==0)
            }
            Divider()
            if total.calls>0 {HStack{metric("非缓存输入",total.input);metric("缓存读取",total.cache);metric("输出",total.output)}}
            if total.calls>0 {
                HStack {
                    Text("输入缓存命中率").foregroundStyle(.secondary)
                    Spacer()
                    Text(metricPercent(total.cacheShare)).fontWeight(.semibold).monospacedDigit()
                }.font(.callout).help("缓存读取量 ÷（非缓存输入量 + 缓存读取量）")
            }
            Text("本机可读取的记录，空白时段可能缺少记录。Token 数与订阅额度消耗比例不同。").font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            if r.partial{Text("部分本机用量记录无法读取，统计可能不完整。").font(.caption).foregroundStyle(.orange)}
        }.padding(14).oledCard(17)
    }
    var body:some View{
        VStack(spacing:12){
            HStack{Text("用量统计").font(.headline);Spacer()
                if loading {ProgressView().controlSize(.small)}
                else{
                    Button{reload+=1} label:{Image(systemName:"arrow.clockwise.circle")}
                        .buttonStyle(.plain).help("重新读取本机用量记录，不查询额度").accessibilityLabel("重新读取本机用量记录")
                }
                Picker("",selection:$filter){ForEach(["全部","Codex","Antigravity"],id:\.self){Text($0).tag($0)}}.labelsHidden().fixedSize()
            }
            Picker("",selection:$days){Text("当日").tag(1);Text("近 7 天").tag(7);Text("近 30 天").tag(30)}.pickerStyle(.segmented).labelsHidden()
            if let r=data{
                summary(r)
                ModelStatistics(report:r,days:days,filter:filter,calls:calls)
                UsageInsights(model:model,report:r,accounts:accounts,days:days,filter:filter,calls:calls)
            }else{Text("正在汇总本机记录…").frame(height:100)}
        }.padding(.horizontal,15).padding(.bottom,12)
        .task(id:String(model.updated?.timeIntervalSince1970 ?? 0)+UsageOwners(accounts:model.rows).key+String(reload)){
            loading=true
            repeat {
                let result=await store.report(accounts:model.rows)
                guard !Task.isCancelled else{return}
                data=result
                loading=false
                // Local day rollover must not wait for the next successful provider refresh.
                let cal=Calendar.current
                let midnight=cal.date(byAdding:.day,value:1,to:cal.startOfDay(for:result.stamp))!
                do{try await Task.sleep(for:.seconds(max(1,midnight.timeIntervalSinceNow+1)))}catch{return}
            }while !Task.isCancelled
        }
    }
}

struct WeekTotals {
    let sevenDays:Counts
    let current:Counts
    let previous:Counts
    func change(calls:Bool)->String{
        let n=calls ? current.calls:current.total
        let prior=calls ? previous.calls:previous.total
        guard prior>0,n>0 else{return "—"}
        return String(format:"%+.1f%%",100*(Double(n)/Double(prior)-1))
    }
}
extension UsageReport {
    func weeks(filter:String)->WeekTotals{
        var cal=Calendar(identifier:.iso8601)
        cal.timeZone = .current
        let monday=cal.dateInterval(of:.weekOfYear,for:stamp)!.start
        let previous=cal.date(byAdding:.day,value:-7,to:monday)!
        let until=cal.date(byAdding:.hour,value:1,to:cal.dateInterval(of:.hour,for:stamp)!.start)!
        let previousCutoff=cal.date(byAdding:.day,value:-7,to:until)!
        let from=cal.date(byAdding:.day,value:-6,to:cal.startOfDay(for:stamp))!
        var now=Counts(),past=Counts(),seven=Counts()
        for (name,hours) in [("Codex",codex),("Antigravity",google)] where filter=="全部" || filter==name {
            for (hour,entry) in hours where hour<until{
                if hour>=from{seven=seven+entry}
                if hour>=monday{now=now+entry}
                if hour>=previous && hour<previousCutoff{past=past+entry}
            }
        }
        return WeekTotals(sevenDays:seven,current:now,previous:past)
    }
    func share(for id:String,days:Int,assignments:[String:String]=[:])->Counts{
        let cal=Calendar.current
        let start=cal.date(byAdding:.day,value:1-days,to:cal.startOfDay(for:stamp))!
        let hours=attributed[id] ?? [:]
        var count=hours.reduce(Counts()){$1.key>=start && $1.key<=stamp ? $0+$1.value:$0}
        for (key,owner) in assignments where owner==id {
            if let group=unlinked[key],group.start>=start,group.start<=stamp{count=count+group.counts}
        }
        return count
    }
}
struct UsageBreakdown {
    var shares=[String:Counts]()
    var groups=[UsageGroup]()
    var hidden=Counts()
    var codex=Counts()
    var pending=Counts()
    var other=Counts()
    var unknown:Counts{codex+pending+other}
}
extension UsageReport {
    func breakdown(accounts:[Account],hidden:Set<String>,assignments:[String:String],days:Int,filter:String)->UsageBreakdown {
        let selected=accounts.filter{filter=="全部" || $0.service==filter}
        let googleIDs=Set(selected.filter{$0.service=="Antigravity"}.map(\.id))
        let valid=assignments.filter{googleIDs.contains($0.value)}
        let slots=slots(days:days,filter:filter)
        let start=slots.first?.date ?? stamp
        var result=UsageBreakdown()
        var knownCodex=Counts(),knownGoogle=Counts()
        for a in selected {
            let amount=share(for:a.id,days:days,assignments:valid)
            if a.service=="Codex" {knownCodex=knownCodex+amount}
            else {knownGoogle=knownGoogle+amount}
            if hidden.contains(a.id) {result.hidden=result.hidden+amount}
            else {result.shares[a.id]=amount}
        }
        if filter != "Codex" {
            for group in unlinked.values where group.start>=start && group.start<=stamp {
                let owner=valid[group.id]
                if owner==nil {result.pending=result.pending+group.counts}
                if let owner,hidden.contains(owner) {continue}
                result.groups.append(group)
            }
            result.groups.sort{$0.start>$1.start}
        }
        result.codex=slots.map(\.c).reduce(Counts(),+)-knownCodex
        result.other=slots.map(\.a).reduce(Counts(),+)-knownGoogle-result.pending
        return result
    }
}
struct UsageInsights:View {
    @ObservedObject var model:Monitor
    let report:UsageReport
    let accounts:[Account]
    let days:Int
    let filter:String
    let calls:Bool
    @State private var assignments=prefs.dictionary(forKey:"usageOwners.v1") as? [String:String] ?? [:]
    @State private var limit=6
    private func value(_ c:Counts)->Int{calls ? c.calls:c.total}
    private func text(_ c:Counts)->String{c.calls==0 ? "—":usageText(value(c),calls:calls)}
    private func fraction(_ title:String,_ amount:Int,_ total:Int,_ color:Color)->some View{
        let ratio=Double(amount)/Double(max(total,1))
        return VStack(spacing:4){
            HStack(spacing:5){
                Text(title).lineLimit(1).truncationMode(.middle)
                Spacer(minLength:1)
                Text(usageText(amount,calls:calls)).foregroundStyle(.secondary)
                Text(ratio>0 && ratio<0.001 ? "<0.1%":String(format:"%.1f%%",ratio*100)).bold().foregroundStyle(color)
            }.font(.caption).monospacedDigit()
            GeometryReader{g in
                Capsule().fill(color.opacity(0.13)).overlay(alignment:.leading){
                    Capsule().fill(color).frame(width:g.size.width*min(1,ratio))
                }
            }.frame(height:4)
        }
    }
    private func reason(_ label:String,_ counts:Counts)->some View{
        HStack(spacing:4){
            Text(label).fixedSize(horizontal:false,vertical:true)
            Spacer(minLength:2)
            Text(text(counts)).monospacedDigit().fixedSize()
        }
    }
    private func storeAssignments(_ mapping:[String:String]){
        let cutoff=report.stamp.addingTimeInterval(-31*86400).timeIntervalSince1970
        assignments=mapping.filter{(Double($0.key.prefix(while:{$0 != "."})) ?? 0)>cutoff}
        prefs.set(assignments,forKey:"usageOwners.v1")
    }
    private func groupPicker(_ group:UsageGroup,accounts:[Account])->some View{
        let active=accounts.first{$0.id==assignments[group.id]}?.id ?? ""
        let selected=Binding<String>(get:{active},set:{id in
            var next=assignments
            next[group.id]=id.isEmpty ? nil:id
            storeAssignments(next)
        })
        return VStack(alignment:.leading,spacing:4){
            Divider()
            HStack{
                Text(timeText(group.start,"M/d HH:mm")+"–"+timeText(group.end,"HH:mm"))
                Spacer()
                Text(usageText(value(group.counts),calls:calls)).bold()
            }.font(.caption).monospacedDigit()
            Picker("会话 "+group.id.suffix(5),selection:selected){
                Text("未归属").tag("")
                ForEach(accounts){a in Text(model.tag(a)+" · "+a.name).tag(a.id)}
            }.controlSize(.small).frame(maxWidth:.infinity)
        }
    }
    var body:some View{
        let w=report.weeks(filter:filter)
        let total=report.slots(days:days,filter:filter).reduce(0){$0+value($1.sum)}
        let split=report.breakdown(accounts:model.rows,hidden:model.hidden,assignments:assignments,days:days,filter:filter)
        let google=accounts.filter{$0.service=="Antigravity"}
        let groups=split.groups
        VStack(alignment:.leading,spacing:11){
            HStack{
                Text("近 7 天日均").font(.headline)
                Spacer()
                Text(w.sevenDays.calls==0 ? "—":calls ? String(format:"%.1f 次",Double(w.sevenDays.calls)/7):usageText(Int((Double(w.sevenDays.total)/7).rounded()))).font(.system(size:18,weight:.semibold,design:.rounded))
            }
            HStack{
                Label("本周",systemImage:"calendar").foregroundStyle(.secondary)
                Spacer()
                Text(text(w.current)).monospacedDigit()
                Text(w.change(calls:calls)).foregroundStyle(mint).bold()
            }.font(.callout)
            HStack{Text("上周同期");Spacer();Text(text(w.previous))}.font(.callout).foregroundStyle(.secondary)
            Text("日均含今天，按 7 天计算。周一开始，对比上周同一星期几、同一小时。").font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            Divider()
            HStack{Text("账号占比").font(.headline);Spacer();Text(days==1 ? "当日":"近 \(days) 天").font(.caption).foregroundStyle(.secondary)}
            if total==0{Text("暂无可统计用量").font(.caption).foregroundStyle(.secondary)}
            else{
                HStack{
                    Text("账号归属率")
                    Spacer()
                    Text(metricPercent(Double(total-value(split.unknown))/Double(total))).bold().monospacedDigit().foregroundStyle(mint)
                }.font(.callout)
                Text("按已读取的记录计算，包含手动指定和隐藏账号。").font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                ForEach(accounts.sorted{value(split.shares[$0.id] ?? Counts())>value(split.shares[$1.id] ?? Counts())}){a in
                    if let amount=split.shares[a.id],value(amount)>0{
                        fraction(model.tag(a)+" · "+a.name,value(amount),total,model.ink(a))
                    }
                }
                if value(split.hidden)>0 {
                    fraction("已隐藏账号",value(split.hidden),total,.secondary)
                }
                if value(split.unknown)>0 {
                    fraction("未归属",value(split.unknown),total,.secondary)
                    VStack(alignment:.leading,spacing:5){
                        if value(split.codex)>0 {reason("Codex · 无法匹配账号",split.codex)}
                        if value(split.pending)>0 {reason("反重力 · 会话缺少账号标识",split.pending)}
                        if value(split.other)>0 {reason("反重力 · 其他记录或缓存",split.other)}
                        Text("以上用量已计入总量。不会根据当前登录账号推算归属。").fixedSize(horizontal:false,vertical:true)
                    }.font(.caption).foregroundStyle(.secondary)
                }
                if !google.isEmpty && !groups.isEmpty{
                    DisclosureGroup("反重力会话归属 · "+String(groups.count)){
                        VStack(alignment:.leading,spacing:9){
                            Text("按日期和会话选择账号，可改回未归属。当天在同一会话切换过账号时，请保留未归属。")
                                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                            DayAssignmentControls(groups:groups,accounts:google,assignments:Binding(get:{assignments},set:storeAssignments))
                            ForEach(groups.prefix(limit)){group in
                                groupPicker(group,accounts:google)
                            }
                            if groups.count>limit{Button("展开更多"){limit+=10}.controlSize(.small)}
                        }.padding(.top,6)
                    }.font(.callout)
                }
            }
        }.padding(14).oledCard(17)
    }
}
