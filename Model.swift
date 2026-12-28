import SwiftUI

// A standalone test executable may sit beside a copied Info.plist.
private let appDefaults:Bool = {
    #if SMOKE || QUOTA_TESTS
    return false
    #else
    return Bundle.main.bundleURL.pathExtension=="app" && Bundle.main.executableURL?.lastPathComponent=="QuotaLens"
    #endif
}()
let prefs=appDefaults ? UserDefaults.standard:UserDefaults(suiteName:"local.xdl.QuotaLens.Tests."+UUID().uuidString)!
func timeText(_ time:Date?,_ pattern:String)->String {
    guard let time=time else{return "—"}
    let f=DateFormatter()
    f.dateFormat=pattern
    return f.string(from:time)
}
struct PanelSizing:Codable,Equatable {
    var width:Double
    var gap:Double
    static let menu=PanelSizing(width:332,gap:11)
    static let floating=PanelSizing(width:364,gap:13)
    var valid:Bool{(304...440).contains(width) && (6...22).contains(gap)}
}

// One common scale keeps the end arcs concentric with the outer rings.
enum DockSizing {
    static let width:CGFloat=74
    static let cap:CGFloat=55
    static let gap:CGFloat=6
    static let step:CGFloat=64+gap
    static func size(count:Int,scale:CGFloat)->CGSize {
        let height=2*cap+step*CGFloat(max(0,count-1))
        return CGSize(width:ceil(width*scale),height:ceil(height*scale))
    }
    static func capacity(height:CGFloat,scale:CGFloat)->Int {
        max(1,1+Int((height/scale-2*cap)/step))
    }
}
struct BubbleSizing:Codable,Equatable {
    var menu=PanelSizing.menu
    var floating=PanelSizing.floating
    static func load()->Self {
        guard let data=prefs.data(forKey:"bubbleSizing"),
              let value=try? JSONDecoder().decode(Self.self,from:data),
              value.menu.valid,value.floating.valid else{return Self()}
        return value
    }
}

enum Season:Int,CaseIterable {
    case spring,summer,autumn,winter

    static func current(_ date:Date=Date(),zone:TimeZone = .current)->Self {
        var cal=Calendar(identifier:.gregorian)
        cal.timeZone=zone
        switch cal.component(.month,from:date) {
        case 3...5:return .spring
        case 6...8:return .summer
        case 9...11:return .autumn
        default:return .winter
        }
    }
    var title:String{["春","夏","秋","冬"][rawValue]}
    var symbol:String{["camera.macro","sun.max","leaf","snowflake"][rawValue]}
}

enum MotionLevel:Int,CaseIterable {
    case subtle,medium,rich
    var title:String{["轻柔","适中","浓郁"][rawValue]}
    var count:Int{[6,10,15][rawValue]}
}

@MainActor final class Monitor:ObservableObject {
    @Published var followSystem=prefs.bool(forKey:"followSystem"){
        didSet{prefs.set(followSystem,forKey:"followSystem")}
    }
    var appearanceMode:Int {
        get{followSystem ? 2:(lightTheme ? 1:0)}
        set {
            followSystem=newValue==2
            lightTheme=followSystem ? Self.systemLight:newValue==1
        }
    }
    static var systemLight:Bool{NSApp.effectiveAppearance.bestMatch(from:[.darkAqua,.aqua]) != .darkAqua}
    func syncAppearance(){
        if followSystem,lightTheme != Self.systemLight {lightTheme=Self.systemLight}
    }
    @Published var lightTheme=prefs.bool(forKey:"lightTheme"){
        didSet{prefs.set(lightTheme,forKey:"lightTheme");status()}
    }
    @Published var seasonal=prefs.bool(forKey:"seasonal"){
        didSet{prefs.set(seasonal,forKey:"seasonal")}
    }
    @Published var seasonalMotion = !prefs.bool(forKey:"staticSeasons"){
        didSet{prefs.set(!seasonalMotion,forKey:"staticSeasons")}
    }
    @Published var motionLevel=MotionLevel(rawValue:prefs.integer(forKey:"motionLevel")) ?? .subtle {
        didSet{prefs.set(motionLevel.rawValue,forKey:"motionLevel")}
    }
    @Published var season=Season.current()
    @Published var panelVisible=false
    func updateSeason(){
        let current=Season.current()
        if current != season {season=current}
    }

    private var positions=[String:Int]()
    @Published var rows=[Account](){
        didSet{
            positions.removeAll()
            for group in Dictionary(grouping:rows,by:{$0.service}).values {
                let ordered=group.sorted{l,r in l.name==r.name ? l.workspace<r.workspace:l.name<r.name}
                for (i,a) in ordered.enumerated(){positions[a.id]=i}
            }
            updateRingChoices()
        }
    }
    @Published var settings=(try? JSONDecoder().decode([String:Subscription].self,from:prefs.data(forKey:"subscriptionSettings") ?? Data())) ?? [:] {
        didSet { updateRingChoices() }
    }
    private var selectedLabels=[String:String]()
    @Published var left=prefs.bool(forKey:"orbLeft")
    @Published var orbDetached=false
    @Published var tucked=false
    @Published var alertsEnabled = !prefs.bool(forKey:"muteNotifications"){
        didSet{
            prefs.set(!alertsEnabled,forKey:"muteNotifications")
            if alertsEnabled {checkPermission(true)}
        }
    }
    @Published var alertDefaults=(try? JSONDecoder().decode(Set<AlertKind>.self,from:prefs.data(forKey:"alertDefaults") ?? Data())) ?? AlertKind.defaults {
        didSet{prefs.set(try? JSONEncoder().encode(alertDefaults),forKey:"alertDefaults")}
    }
    @Published var permission=AlertPermission.unknown
    var checkPermission:(Bool)->Void={_ in}
    var testNotification:()->Void={}
    var deliver:(String,String,[QuotaAlert])->Void={_,_,_ in}
    @Published var hoverEnabled = !prefs.bool(forKey:"disableHover"){
        didSet{prefs.set(!hoverEnabled,forKey:"disableHover");status()}
    }
    @Published var dimmed=false
    @Published var temporaryQuota:(account:String,label:String)?
    @Published var idleFade = !prefs.bool(forKey:"disableIdleFade"){
        didSet{prefs.set(!idleFade,forKey:"disableIdleFade");status()}
    }
    @Published var resetPulse = !prefs.bool(forKey:"disableResetPulse"){
        didSet{prefs.set(!resetPulse,forKey:"disableResetPulse")}
    }
    @Published var exhaustionLock = !prefs.bool(forKey:"disableExhaustionLock"){
        didSet{prefs.set(!exhaustionLock,forKey:"disableExhaustionLock")}
    }
    @Published var scrollPreview = !prefs.bool(forKey:"disableScrollPreview"){
        didSet{
            prefs.set(!scrollPreview,forKey:"disableScrollPreview")
            if !scrollPreview {temporaryQuota=nil}
        }
    }
    @Published var autoTuck=prefs.bool(forKey:"autoTuck"){
        didSet{prefs.set(autoTuck,forKey:"autoTuck");status()}
    }
    @Published var hideInFullScreen=prefs.bool(forKey:"hideInFullScreen"){
        didSet{prefs.set(hideInFullScreen,forKey:"hideInFullScreen");status()}
    }
    @Published var orbEnabled = !prefs.bool(forKey:"hideOrb") {
        didSet {prefs.set(!orbEnabled,forKey:"hideOrb");status()}
    }
    @Published var diameter:Double = {
        let n=prefs.double(forKey:"orbDiameter")
        return (44...88).contains(n) ? n:64
    }() {
        didSet {prefs.set(diameter,forKey:"orbDiameter");status()}
    }
    @Published var sizing=BubbleSizing.load(){
        didSet{
            guard oldValue != sizing else{return}
            prefs.set(try? JSONEncoder().encode(sizing),forKey:"bubbleSizing")
            status()
        }
    }
    var scale:CGFloat{CGFloat(diameter/64)}
    @Published var page=0
    @Published var capacity=10
    @Published var busy=false
    @Published var refreshing=Set<String>()
    @Published var offline=false
    @Published var identityStatus=[String:String]()
    @Published var checkingID:String?
    var identityQuery:(Account) async ->Failure?=checkLoginIdentity
    private var recoveryPending=false
    private var lastRecovery=Date.distantPast
    private var expiredLabels=Set<String>()
    func networkChanged(available:Bool,routeChanged:Bool=false){
        let restored=offline && available
        offline = !available
        if !available {pause("network");return}
        suspended.remove("network")
        if restored || routeChanged {recoverNetwork()}
    }
    func recoverNetwork(){
        guard !stopping,!manualOnly else{return}
        recoveryPending=true
        refresh(.automatic)
    }
    func checkIdentity(_ a:Account){
        guard !stopping,!busy,!login,suspended.isEmpty,connections.contains(a.source),
              PollPolicy.due(a,at:now(),trigger:.manual,activeService:nil,manualOnly:manualOnly) else{return}
        checkingID=a.id
        busy=true
        Task{
            defer{busy=false;checkingID=nil}
            let failure=await identityQuery(a)
            guard !stopping,let current=rows.first(where:{$0.id==a.id && $0.source==a.source}) else{return}
            if let failure {
                identityStatus[a.id]=failure.message
                if failure.status==401 || failure.status==403 || failure.status==429 || failure.retryAt != nil {
                    applyRefresh(ConnectionResult(problems:[current.source:failure]),requested:[current.source])
                }
            }else{
                identityStatus[a.id]="登录身份匹配 · "+timeText(now(),"HH:mm:ss")+(current.delay?.auth==true ? "，请刷新额度核验权限":"")
            }
        }
    }
    func markExpired(){
        let time=now()
        let expired=Set(rows.flatMap{a in a.limits.filter{!$0.current(at:time)}.map{a.id+$0.label}})
        if expired != expiredLabels {
            expiredLabels=expired
            objectWillChange.send()
            updateRingChoices()
            status()
        }
        for i in rows.indices where rows[i].issue.isEmpty && !rows[i].isLive(at:time) {
            rows[i].issue=manualOnly ? "历史记录 · 可手动刷新":"缓存已过期 · 等待刷新"
        }
    }
    @Published var login=false
    @Published var signing=""
    @Published var notice=""
    @Published var failures=[String:String]()
    @Published var installedCodex=codexPath() != nil
    @Published var installedAgy=agyPath() != nil
    var welcome:Bool{connections.isEmpty}
    @Published var candidates=[Account]()
    @Published var lookingFor=""
    var rosterKey=ManualRoster.key
    @Published var previousLists=[ManualRoster]()
    var query:([String]) async -> ConnectionResult = {await checkConnections($0)}
    var stopping=false
    var cancelRequested=false
    var signedIn:()->Void={}
    @Published var updated:Date?
    var connections:[String]{rows.map{$0.source}}
    @Published var hidden=Set<String>()
    @Published var manualOnly=prefs.bool(forKey:"manualOnly"){
        didSet{prefs.set(manualOnly,forKey:"manualOnly");if manualOnly {recoveryPending=false}}
    }
    var suspended=Set<String>()
    var now:()->Date={Date()}
    var activeClient:()->String?={
        switch NSWorkspace.shared.frontmostApplication?.bundleIdentifier?.lowercased(){
        case "com.google.antigravity":return "Antigravity"
        case "com.openai.codex":return "Codex"
        default:return nil
        }
    }
    func pause(_ reason:String){suspended.insert(reason)}
    func resume(_ reason:String){
        if suspended.remove(reason) != nil && suspended.isEmpty {recoverNetwork()}
    }
    var visible:[Account]{rows.filter{!hidden.contains($0.id)}}
    var status:()->Void={}
    var process:Process?
    var timer:Timer?
    func saveRoster(){
        let selected=ManualRoster(accounts:rows,hidden:hidden)
        guard let data=try? JSONEncoder().encode(selected) else{return}
        prefs.set(data,forKey:rosterKey)
        if !previousLists.isEmpty {previousLists=[]}
    }
    func restoreRoster(_ stored:ManualRoster){
        rows=stored.accounts
        hidden=stored.hidden
        updated=rows.compactMap(\.stamp).max()
        for row in rows where row.delay != nil {failures[row.source]=row.issue}
        for i in rows.indices where rows[i].issue.isEmpty && !rows[i].live {
            rows[i].issue=manualOnly ? "历史记录 · 可手动刷新":"等待刷新"
        }
        if prefs.object(forKey:rosterKey)==nil {saveRoster()}
        refresh(.automatic)
    }
    func start(previousDomain:[String:Any]?=nil){
        if prefs.object(forKey:rosterKey) != nil {
            restoreRoster(ManualRoster.load(prefs.data(forKey:rosterKey)))
        }else{
            let domain=previousDomain ?? (appDefaults ? Bundle.main.bundleIdentifier.flatMap{prefs.persistentDomain(forName:$0)} : nil) ?? [:]
            let previous=ManualRoster.previousSelections(in:domain)
            if previous.count>1 {previousLists=previous}
            else {restoreRoster(previous.first ?? ManualRoster())}
        }
        // Old refresh interval preferences are intentionally ignored.
        timer=Timer.scheduledTimer(withTimeInterval:5,repeats:true){ [weak self] _ in
            Task{@MainActor in
                guard let self,!self.stopping else{return}
                self.markExpired()
                if !self.manualOnly {self.refresh(.automatic)}
            }
        }
    }
    func refresh(_ trigger:PollTrigger = .manual,only:String?=nil){
        guard !stopping,previousLists.isEmpty,!busy,!login,suspended.isEmpty,!rows.isEmpty else{return}
        guard trigger == .manual || !manualOnly else{return}
        let time=now(),client=activeClient()
        let retry=recoveryPending && trigger == .automatic && time.timeIntervalSince(lastRecovery)>=60
        let reason:PollTrigger=retry ? .reconnected:trigger
        if retry {recoveryPending=false;lastRecovery=time}
        let paths=rows.filter{(only==nil || only==$0.source) && PollPolicy.due($0,at:time,trigger:reason,activeService:client,manualOnly:manualOnly)}.map(\.source)
        guard !paths.isEmpty else{return}
        refreshing=Set(paths)
        busy=true
        Task {
            defer{busy=false;refreshing=[]}
            guard !stopping,suspended.isEmpty,trigger == .manual || !manualOnly else{return}
            let result=await query(paths)
            guard !stopping else{return}
            applyRefresh(result,requested:Set(paths))
        }
    }
    func evaluateAlerts(_ row:inout Account,previous:Account?) {
        let allowed=alertsEnabled && !hidden.contains(row.id)
        let enabled:Set<AlertKind>=allowed ? (subscription(row).alerts ?? alertDefaults):[]
        let events:[QuotaAlert]
        if row.delay != nil {
            events=row.failureAlerts(previous:previous?.delay,enabled:enabled)
        }else{
            row.alertWindows=previous?.alertWindows
            // On upgrade use the last successful reading as evidence of a reset.
            if row.alertWindows==nil,let previous,let stamp=previous.stamp {
                var baseline=previous
                baseline.issue=""
                _=baseline.alerts(enabled:[],at:stamp)
                row.alertWindows=baseline.alertWindows?.mapValues{
                    AlertWindow(reset:$0.reset,remaining:$0.remaining)
                }
            }
            events=row.alerts(enabled:enabled,at:now())
        }
        guard !events.isEmpty else{return}
        let tag=subscription(row).tag.trimmingCharacters(in:.whitespacesAndNewlines)
        let title=tag.isEmpty || tag.contains("@") ? row.service+" · 账号 "+String((positions[row.id] ?? 0)+1):tag+" · "+row.service
        deliver(title,row.id,events)
    }
    func applyRefresh(_ result:ConnectionResult,requested:Set<String>?=nil){
        let time=now()
        var next=rows
        for i in next.indices {
            let original=next[i],path=original.source
            if let requested,!requested.contains(path){continue}
            identityStatus[original.id]=nil
            var error=result.problems[path] ?? Failure(result.errors[path] ?? "未连接")
            if let fresh=result.rows.first(where:{$0.source==path}){
                if fresh.id==original.id && fresh.service==original.service && fresh.live {
                    next[i]=fresh
                    next[i].delay=nil
                    failures[path]=nil
                    evaluateAlerts(&next[i],previous:original)
                    continue
                }
                error=fresh.id==original.id && fresh.service==original.service
                    ? Failure("服务返回的额度已过期，等待更新")
                    : Failure("登录账号已变更，请核对账号",401)
            }
            let delay=PollDelay.after(error,previous:original.delay,now:time)
            let message=error.message+(delay.auth ? " · 已暂停自动刷新":(manualOnly && !delay.limited ? "":" · "+timeText(delay.until,"M/d HH:mm:ss")+" 后重试"))
            failures[path]=message
            next[i].delay=delay
            next[i].issue=message+" · 历史记录"
            evaluateAlerts(&next[i],previous:original)
        }
        rows=next
        saveRoster()
        updated=rows.isEmpty ? nil:time
        status()
    }
    func addSelected(_ a:Account){
        guard connectionJobs([a.source]).contains(a.source),a.live else{notice="请重新查询后添加。";return}
        if let old=rows.first(where:{$0.source==a.source}),old.id != a.id{
            notice="该登录位置已绑定其他账号，请先移除原连接。"
            return
        }
        let prior=rows.first{$0.id==a.id}
        if let i=rows.firstIndex(where:{$0.id==a.id}){
            guard rows[i].source==a.source else{notice="该账号已经添加。";return}
            rows[i]=a
        }else{rows.append(a)}
        hidden.remove(a.id)
        identityStatus[a.id]=nil
        if alertsEnabled {checkPermission(true)}
        if let index=rows.firstIndex(where:{$0.id==a.id}){
            var fresh=a
            evaluateAlerts(&fresh,previous:prior)
            rows[index]=fresh
        }
        failures[a.source]=nil
        candidates.removeAll{$0.id==a.id}
        saveRoster()
        updated=Date()
        notice="已添加 "+a.name
        status()
    }
    func discover(_ google:Bool){
        guard !busy && !login && !stopping else{return}
        let service=google ? "Antigravity":"Codex"
        candidates=[]
        if lookingFor==service {lookingFor="";notice="";return}
        lookingFor=service
        let root=support+"/Logins/"
        let folders=google ? [agySource]+linkedAgyHomes() : [codexFile]+((try? FileManager.default.contentsOfDirectory(atPath:root)) ?? []).map{root+$0}.filter(managedHome)
        busy=true;notice="正在查找 "+service+" 登录…"
        Task{
            let available=folders.filter{!connections.contains($0)}
            let result=available.isEmpty ? ConnectionResult():await query(available)
            busy=false
            guard !stopping,lookingFor==service else{return}
            candidates=merge(result.rows,previous:[]).filter{a in a.live && !rows.contains{$0.id==a.id}}
            notice=candidates.isEmpty ? "没有可添加的登录，可选择登录新账号。":"仅点击「添加」的账号会被监控。"

        }
    }
    func clearSearch(){
        lookingFor="";candidates=[]
        if !login {notice=""}
    }
    func openUninstaller(){
        let helper=Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/卸载 QuotaLens.app")
        guard Bundle(url:helper)?.bundleIdentifier=="local.xdl.QuotaLensUninstaller" else {
            uninstallError()
            return
        }
        NSWorkspace.shared.openApplication(at:helper,configuration:.init()){_,error in
            if error != nil {Task{@MainActor in self.uninstallError()}}
        }
    }
    private func uninstallError(){
        let alert=NSAlert()
        alert.messageText="无法打开卸载工具"
        alert.informativeText="请从新版安装镜像打开“卸载 QuotaLens”。未清除任何数据。"
        NSApp.activate(ignoringOtherApps:true)
        alert.runModal()
    }
    func install(_ google:Bool){
        let link=google ? "https://antigravity.google/docs/cli/getting-started":"https://developers.openai.com/codex/cli/"
        NSWorkspace.shared.open(URL(string:link)!)
    }
    func cancelLogin(){
        guard let p=process,p.isRunning else{return}
        cancelRequested=true
        p.terminate()
    }
    func signIn(_ existing:String?=nil,google:Bool=false,independent:Bool=false) {
        guard !login && !busy && !stopping,!offline else{return}
        if let existing,rows.contains(where:{$0.source==existing && $0.waitingForLimit}) {return}
        clearSearch()
        guard let cli=google ? agyPath():codexPath() else{install(google);return}
        let standalone=google && (independent || (existing != nil && existing != agySource))
        let folder=existing ?? (google ? agyRoot:support+"/Logins/")+UUID().uuidString
        if standalone && !managedAgy(folder){notice="独立目录无效";return}
        if !google && !managedHome(folder) && folder != codexFile {notice="登录目录无效";return}
        let p=Process()
        do {
            if (!google && folder != codexFile) || standalone {
                try FileManager.default.createDirectory(atPath:folder,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
            }
            if google {
                try configureAgy(p,cli,["login"],standalone ? folder:agySource)
            } else {
                p.executableURL=URL(fileURLWithPath:cli)
                p.currentDirectoryURL=FileManager.default.homeDirectoryForCurrentUser
                p.arguments=["login"]
                var env=cliEnvironment(cli)
                env["CODEX_HOME"]=folder
                p.environment=env
            }
        }catch{notice=(error as? Failure)?.message ?? "无法准备登录目录";return}
        p.standardInput=FileHandle.nullDevice
        p.standardOutput=FileHandle.nullDevice
        p.standardError=FileHandle.nullDevice
        p.terminationHandler={proc in
            Task{@MainActor in
                self.process=nil
                if self.stopping{self.login=false;return}
                if standalone && proc.terminationStatus==0 && !self.cancelRequested {
                    do {
                        try await Task.detached(priority:.utility){try linkAgy(cli,folder)}.value

                    }catch{
                        self.login=false;self.signing=""
                        self.notice=(error as? Failure)?.message ?? "无法核实登录结果，请重试。"
                        self.signedIn()
                        return
                    }
                }
                self.login=false
                if proc.terminationStatus==0 && !self.cancelRequested {
                    let key=self.signing
                    self.notice="正在核对账号和额度…"
                    self.busy=true
                    let result=await self.query([key])
                    self.busy=false;self.signing=""
                    guard !self.stopping else{return}
                    if let a=result.rows.first(where:{$0.source==key}) {self.addSelected(a)}
                    else {self.notice=result.errors[key] ?? "未读到额度，请在已有登录中重试。"}

                }else{
                    self.signing=""
                    self.notice=self.cancelRequested ? "已取消登录。":"未完成登录。请更新官方 CLI 后重试。"
                }
                self.signedIn()
            }
        }
        do {
            if standalone && existing==nil && (try? agyIdentity(cli,folder)) != nil {
                notice="当前 CLI 未隔离登录状态，已停止添加，避免切换默认账号。"
                return
            }
            cancelRequested=false
            try p.run()
            process=p;login=true
            signing=google && !standalone ? agySource:folder
            notice="请在系统浏览器中完成官方登录。"
        }catch{notice="无法启动官方客户端，请重新检测。"}
    }
    // Only permute the slots occupied by the current filter. Use current records
    // so a refresh during a drag cannot replace fresh data with a snapshot.
    func moveAccount(_ id:String,in ids:[String],to insertion:Int){
        let scope=Set(ids)
        let slots=rows.indices.filter{scope.contains(rows[$0].id) && !hidden.contains(rows[$0].id)}
        guard !stopping,scope.count==ids.count,slots.map({rows[$0].id})==ids,
              let from=ids.firstIndex(of:id),(0...ids.count).contains(insertion) else{return}
        let to=insertion > from ? insertion-1:insertion
        guard to != from else{return}
        var ordered=slots.map{rows[$0]}
        let moved=ordered.remove(at:from)
        ordered.insert(moved,at:to)
        var result=rows
        for (slot,account) in zip(slots,ordered){result[slot]=account}
        rows=result
        if let index=rings.firstIndex(where:{$0.account.id==id}){
            page=max(0,min(page,index))
            if index>=page+capacity {page=index-capacity+1}
        }
        saveRoster()
        status()
    }
    func hide(_ a:Account){
        hidden.insert(a.id);saveRoster();status()
    }
    func unhide(){hidden=[];saveRoster();status()}
    func remove(_ path:String){
        for a in rows where a.source==path{hidden.remove(a.id);identityStatus[a.id]=nil}
        rows.removeAll{$0.source==path}
        failures[path]=nil
        clearSearch()
        saveRoster()
        if rows.isEmpty{updated=nil}
        status()
    }
}

struct Subscription:Codable {
    var hidden=Set<String>()
    var rings:Set<String>
    var tint:Int
    var colors=[String:Int]()
    var tag=""
    var alerts:Set<AlertKind>?
}
let palette:[Color]=[mint,violet,.blue,.orange,.pink,.cyan,.indigo,.red,.green,.yellow]
extension Account {
    var choices:[String] {
        var labels=[String]()
        if live {labels=expected}
        for q in limits where !labels.contains(q.label){labels.append(q.label)}
        return labels
    }
}
struct Ring:Identifiable {
    var account:Account
    var label:String
    var color:Color
    var badge:String
    var id:String{account.id}
    var quota:Limit?{account.live ? account.limits.first{$0.label==label && $0.current(at:Date()) && (0...100).contains($0.percent)}:nil}
    var temporary=false
    var exhausted:Bool {quota?.percent==0 && quota?.inferred != true}
    func isNearReset(at now:Date)->Bool{
        guard account.isLive(at:now),let q=quota,q.inferred != true,let reset=q.reset else{return false}
        let seconds=reset.timeIntervalSince(now)
        return seconds>0 && seconds<1800
    }
    var period:String{
        let w=label.components(separatedBy:" · ").last ?? label
        let group=temporary && account.service=="Antigravity" ? (label.hasPrefix("Gemini") ? "G · ":"C/G · "):""
        return group+(quota?.inferred==true ? "≈":"")+(w=="每周" ? "周":w.replacingOccurrences(of:" 小时",with:"h"))
    }
}
extension Monitor {
    func subscription(_ a:Account)->Subscription {
        if var stored=settings[a.id]{
            if stored.rings.isEmpty {stored.rings=[preferredRing(a)]}
            return stored
        }
        let idx=positions[a.id] ?? 0
        return Subscription(rings:[preferredRing(a)],tint:(idx*2+(a.service=="Codex" ? 0:1))%palette.count)
    }
    func preferredRing(_ a:Account)->String {
        let preferred=a.service=="Codex" ? "5 小时":"Gemini · 每周"
        let label=a.limits.first{$0.label==preferred}?.label ?? a.limits.first?.label ?? preferred
        return label
    }
    func save(_ a:Account,_ edit:(inout Subscription)->Void){
        var s=subscription(a)
        edit(&s)
        if s.rings.isEmpty {s.rings=subscription(a).rings}
        settings[a.id]=s
        prefs.set(try? JSONEncoder().encode(settings),forKey:"subscriptionSettings")
        status()
    }
    func ink(_ a:Account,_ label:String="")->Color {
        let s=subscription(a)
        let index=s.colors[label] ?? s.tint
        return palette.indices.contains(index) ? palette[index]:mint
    }
    // Cache the winning label, never the percentage. Keep the previous choice on ties.
    private func updateRingChoices(){
        var next=[String:String]()
        for a in rows {
            let selected=subscription(a).rings
            let previous=selectedLabels[a.id].flatMap{selected.contains($0) ? $0:nil}
            let candidates=a.live ? a.limits.filter{selected.contains($0.label) && $0.current(at:Date()) && (0...100).contains($0.percent)}:[]
            let best=candidates.min{lhs,rhs in
                if lhs.percent != rhs.percent {return lhs.percent < rhs.percent}
                return lhs.label==previous && rhs.label != previous
            }
            next[a.id]=best?.label ?? previous ?? selected.sorted().first
        }
        selectedLabels=next
    }
    func ringLabel(_ a:Account)->String {
        selectedLabels[a.id] ?? subscription(a).rings.sorted().first ?? preferredRing(a)
    }
    func defaultName(_ a:Account)->String {
        if a.service=="Codex" {return "Codex"}
        let label=ringLabel(a)
        if label.hasPrefix("Gemini"){return "Gemini"}
        if label.hasPrefix("Claude"){return "Claude/GPT"}
        return "反重力"
    }
    func tag(_ a:Account)->String {
        let saved=subscription(a).tag.trimmingCharacters(in:.whitespacesAndNewlines)
        return saved.isEmpty ? defaultName(a):saved
    }
    func rename(_ a:Account,_ text:String){
        save(a){$0.tag=text.components(separatedBy:.newlines).joined(separator:" ")}
    }
    func displayedLabel(_ a:Account)->String{
        if let item=temporaryQuota,item.account==a.id,a.live,a.limits.contains(where:{$0.label==item.label}) {return item.label}
        return ringLabel(a)
    }
    var rings:[Ring]{
        visible.map{a in
            let label=displayedLabel(a)
            let custom=subscription(a).tag
            let badge=custom.isEmpty && a.service=="Antigravity" ? (label.hasPrefix("Gemini") ? "Gemini":label.hasPrefix("Claude") ? "Claude/GPT":"反重力"):tag(a)
            return Ring(account:a,label:label,color:ink(a,label),badge:badge,temporary:label != ringLabel(a))
        }
    }
}
