import Foundation
import CryptoKit

typealias JSON = [String:Any]
let home = FileManager.default.homeDirectoryForCurrentUser.path
let support = home + "/Library/Application Support/QuotaLens"
let codexFile=home+"/.codex"
let agySource="official:agy"
func managedHome(_ value:String)->Bool{
    let root=support+"/Logins/"
    guard value.hasPrefix(root),UUID(uuidString:String(value.dropFirst(root.count))) != nil else{return false}
    let url=URL(fileURLWithPath:value)
    return url.resolvingSymlinksInPath().path==value
}
func read(_ path:String) -> JSON {
    guard let data = try? Data(contentsOf:URL(fileURLWithPath:path)),
          let obj = try? JSONSerialization.jsonObject(with:data) as? JSON else {return [:]}
    return obj
}
func hashID(_ str:String) -> String {
    SHA256.hash(data:Data(str.utf8)).prefix(12).map{String(format:"%02x",$0)}.joined()
}
struct Limit: Codable {
    let label:String
    let percent:Double
    let reset:Date?
    var inferred:Bool? = nil
    var origin:String? = nil
    func current(at time:Date)->Bool {reset.map{$0>time} ?? true}
    var value:String { percent > 0 && percent < 1 ? "<1%" : (percent > 99 && percent < 100 ? ">99%" : "\(Int(percent.rounded()))%") }
}
// Kept with each account so a restart cannot re-arm an unchanged window.
struct AlertWindow:Codable {
    var reset:Date?
    var remaining:Double
    var lowestBand=100
}
struct Account: Identifiable,Codable {
    var service:String
    var name:String
    var workspace:String = ""
    var plan:String = ""
    var limits:[Limit] = []
    var stamp:Date? = nil
    var issue:String = ""
    var source:String = ""
    var attempts:[String]? = nil
    var delay:PollDelay?
    var alertWindows:[String:AlertWindow]?
    var id:String {hashID(service + name.lowercased() + workspace)}
    func isLive(at date:Date)->Bool {issue.isEmpty && limits.contains{$0.current(at:date)} && date.timeIntervalSince(stamp ?? .distantPast) < PollPolicy.background+60}
    var live:Bool {isLive(at:Date())}
    var low:Limit? {limits.min{$0.percent < $1.percent}}
}
struct Failure:Error {
    let message:String
    let status:Int?
    let retryAt:Date?
    let network:Bool
    init(_ s:String,_ code:Int?=nil,retryAt:Date?=nil,network:Bool=false){
        message=s;status=code;self.retryAt=retryAt;self.network=network
    }
}
struct PollDelay:Codable {
    var attempts:Int
    var until:Date?
    var auth:Bool
    var limited:Bool
    var network:Bool?
    static func after(_ failure:Failure,previous:PollDelay?,now:Date)->Self{
        let auth=failure.status==401 || failure.status==403
        let limited=failure.status==429
        let attempts=min(7,(previous?.attempts ?? 0)+1)
        let base:Double=limited ? 900:180
        let wait=min(3600,base*pow(2,Double(attempts-1)))
        let deadline=max(now.addingTimeInterval(wait),failure.retryAt ?? .distantPast)
        return Self(attempts:attempts,until:auth ? nil:deadline,auth:auth,limited:limited || failure.retryAt != nil,network:failure.network)
    }
}

enum PollTrigger {case automatic,open,manual,reconnected}
enum PollPolicy {
    static let active:TimeInterval=180
    static let background:TimeInterval=900
    static func due(_ a:Account,at now:Date,trigger:PollTrigger,activeService:String?,manualOnly:Bool)->Bool{
        if let delay=a.delay {
            if delay.limited,let end=delay.until,end>now{return false}
            if trigger == .manual{return true}
            guard !manualOnly,!delay.auth,let end=delay.until else{return false}
            return now>=end || (trigger == .reconnected && delay.network==true && !delay.limited)
        }
        if trigger == .manual{return true}
        guard !manualOnly else{return false}
        guard let stamp=a.stamp,!a.limits.isEmpty else{return true}
        if a.limits.contains(where:{q in
            guard let reset=q.reset else{return false}
            return reset>stamp && now.timeIntervalSince(reset)>=5
        }){return true}
        let ttl=(trigger == .open || activeService==a.service) ? active:background
        return now.timeIntervalSince(stamp)>=ttl
    }
}
func merge(_ rows:[Account],previous:[Account]) -> [Account] {
    var map=[String:Account]()
    for var a in previous {
        if a.issue.isEmpty {a.issue="未连接 · 上次记录"}
        if let t=map[a.id]?.stamp,t >= (a.stamp ?? .distantPast) {continue}
        if a.stamp != nil {map[a.id]=a}
    }
    for var a in rows.sorted(by:{$0.source < $1.source}) {
        if let old=map[a.id] {
            if old.live {
                if !a.live {continue}
                if old.source==codexFile {
                    var primary=old
                    primary.combine(a)
                    map[a.id]=primary
                    continue
                }
                a.combine(old)
            }
            if !a.live {a.limits=old.limits;a.stamp=old.stamp;a.plan=old.plan}
        }
        map[a.id]=a
    }
    return map.values.sorted{l,r in
        if l.service != r.service {return l.service=="Codex"}
        if l.live != r.live{return l.live}
        return l.name==r.name ? l.workspace<r.workspace : l.name<r.name
    }
}

struct ManualRoster:Codable{
    // This key belongs to the current macOS user's QuotaLens preferences.
    // A deliberately empty roster must also take precedence over all old copies.
    static let key="accountSelection.v1"
    static func previousSelections(in domain:[String:Any])->[Self] {
        let prefix="manualRoster."
        var choices=[Self]()
        for (name,value) in domain where name.hasPrefix(prefix) {
            let suffix=name.dropFirst(prefix.count)
            guard suffix.count==24,suffix.allSatisfy({$0.isHexDigit}),let data=value as? Data else{continue}
            let saved=load(data)
            if !choices.contains(where:{old in
                old.hidden==saved.hidden && old.accounts.map(\.id)==saved.accounts.map(\.id)
                    && old.accounts.map(\.source)==saved.accounts.map(\.source)
            }){choices.append(saved)}
        }
        // A timestamp says when a quota was read, not when a user removed an account.
        // Never merge conflicting lists or infer consent from a recent refresh.
        return choices.sorted{($0.accounts.compactMap(\.stamp).max() ?? .distantPast) >
                              ($1.accounts.compactMap(\.stamp).max() ?? .distantPast)}
    }
    var accounts:[Account]=[]
    var hidden=Set<String>()
    static func load(_ data:Data?)->Self {
        guard let data=data,var stored=try? JSONDecoder().decode(Self.self,from:data) else{return Self()}
        var ids=Set<String>(),sources=Set<String>()
        stored.accounts=stored.accounts.filter{a in
            guard connectionJobs([a.source]).contains(a.source),!ids.contains(a.id),!sources.contains(a.source) else{return false}
            ids.insert(a.id);sources.insert(a.source)
            return true
        }
        stored.hidden.formIntersection(stored.accounts.map{$0.id})
        return stored
    }
}
