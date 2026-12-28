import Foundation

// Serialize launch with shutdown so an in-flight refresh cannot start a fallback after Quit.
final class QuotaProcesses: @unchecked Sendable {
    static let shared=QuotaProcesses()
    private let lock=NSLock()
    private var stopped=false
    private var active=[ObjectIdentifier:Process]()
    func launch(_ process:Process) throws {
        lock.lock()
        defer {lock.unlock()}
        guard !stopped else{throw CancellationError()}
        try process.run()
        active[ObjectIdentifier(process)]=process
    }
    func release(_ process:Process){
        lock.lock()
        active[ObjectIdentifier(process)]=nil
        lock.unlock()
    }
    func stop(){
        lock.lock()
        stopped=true
        let children=Array(active.values)
        lock.unlock()
        for child in children where child.isRunning {child.terminate()}
    }
}

let agWindows=["Gemini · 5 小时","Gemini · 每周","Claude / GPT · 5 小时","Claude / GPT · 每周"]
let codexWindows=["5 小时","每周"]
let cliPaths=["/Applications/ChatGPT.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex","/Applications/Codex.app/Contents/Resources/codex","/opt/homebrew/bin/codex","/usr/local/bin/codex"]

extension Account {
    var expected:[String]{service=="Codex" ? codexWindows:agWindows}
    var gaps:[String]{expected.filter{key in !limits.contains{$0.label==key}}}
    mutating func addLimits(_ incoming:[Limit],via origin:String){
        for var q in incoming {
            if q.origin==nil {q.origin=origin}
            if let i=limits.firstIndex(where:{$0.label==q.label}){
                if limits[i].inferred==true && q.inferred != true {limits[i]=q}
                else if limits[i].reset==nil,q.reset != nil,limits[i].percent==q.percent,q.inferred != true {
                    limits[i]=Limit(label:q.label,percent:q.percent,reset:q.reset,inferred:limits[i].inferred,origin:limits[i].origin)
                }
            }else{limits.append(q)}
        }
    }
    mutating func trace(_ channel:String){
        if attempts==nil{attempts=[]}
        if attempts?.contains(channel) != true {attempts?.append(channel)}
    }
    mutating func combine(_ other:Account) {
        guard id==other.id,service==other.service,workspace==other.workspace,
              name.contains("@"),name.lowercased()==other.name.lowercased(),other.live else{return}
        if !plan.isEmpty && !other.plan.isEmpty && plan.lowercased() != other.plan.lowercased(){return}
        if plan.isEmpty{plan=other.plan}
        addLimits(other.limits,via:"同账号补查")
        for source in other.attempts ?? []{trace(source)}
        removeRedundant()
    }
    mutating func removeRedundant(){
        let known=limits.filter{!$0.label.hasSuffix("周期未知")}
        limits.removeAll{q in
            guard q.label.hasSuffix("周期未知"),let time=q.reset else{return false}
            let group=q.label.components(separatedBy:" · ")[0]
            return known.contains{$0.label.hasPrefix(group+" · ") && $0.reset==time}
        }
    }
}

// Keep diagnostics in memory only; only the classified reason reaches preferences or UI.
private final class CLIErrorReader: @unchecked Sendable {
    let pipe=Pipe()
    private let complete=DispatchGroup()
    private var bytes=Data()
    func start(){
        complete.enter()
        DispatchQueue.global(qos:.utility).async {
            defer{self.complete.leave()}
            let f=self.pipe.fileHandleForReading
            while let chunk=try? f.read(upToCount:8192), !chunk.isEmpty {
                self.bytes.append(chunk)
                if self.bytes.count>32768 {self.bytes.removeFirst(self.bytes.count-32768)}
            }
        }
    }
    func text()->String {
        complete.wait()
        return String(decoding:bytes,as:UTF8.self)
    }
}

func cliFailure(_ diagnostic:String,now:Date=Date())->Failure? {
    let lower=diagnostic.lowercased()
    func matches(_ pattern:String)->Bool{lower.range(of:pattern,options:.regularExpression) != nil}
    var retry:Date?
    let pattern=#"(?i)retry[-_ ]?after(?:seconds)?["']?\s*[:=]?\s*["']?([0-9]+(?:\.[0-9]+)?|[A-Za-z]{3}, \d\d [A-Za-z]{3} \d{4} \d\d:\d\d:\d\d GMT)"#
    if let re=try? NSRegularExpression(pattern:pattern),
       let match=re.firstMatch(in:diagnostic,range:NSRange(diagnostic.startIndex...,in:diagnostic)),
       let range=Range(match.range(at:1),in:diagnostic){
        let value=String(diagnostic[range])
        if let seconds=Double(value),seconds.isFinite{retry=now.addingTimeInterval(seconds)}
        else{
            let f=DateFormatter()
            f.locale=Locale(identifier:"en_US_POSIX")
            f.timeZone=TimeZone(secondsFromGMT:0)
            f.dateFormat="EEE, dd MMM yyyy HH:mm:ss 'GMT'"
            retry=f.date(from:value)
        }
    }
    if retry != nil || matches(#"\b429\b|too many requests|rate[ _-]?limit(?:ed| exceeded| reached|ing)?\b|resource_exhausted"#){
        return Failure("请求受限",429,retryAt:retry)
    }
    if matches(#"\b(401|403)\b|unauthenticated|unauthorized|invalid_grant|login required|not (?:signed|logged) in|not authenticated|authentication failed|please (?:sign|log) in|permission_denied|token (?:has )?(?:expired|revoked)|authentication required"#){
        return Failure("授权异常，请核对登录或权限",401)
    }
    if matches(#"method not found|unsupported (?:version|command)|unknown (?:flag|command)|unrecognized (?:option|argument)|update required|upgrade required|\b-?32601\b"#){
        return Failure("客户端版本不兼容，请更新官方 CLI")
    }
    if matches(#"timed? ?out|deadline exceeded|timeout|超时"#) {return Failure("网络请求超时",network:true)}
    if matches(#"proxyconnect|proxy error|proxy refused|socks[45]|proxy authentication"#) {return Failure("代理连接失败",network:true)}
    if matches(#"no such host|dns error|failed to lookup|name resolution|could not resolve"#) {return Failure("域名解析失败",network:true)}
    if matches(#"certificate|tls handshake|ssl error"#) {return Failure("安全连接失败，请检查网络和系统时间",network:true)}
    if matches(#"network|connection (?:refused|reset|closed)|broken pipe|failed to connect|connect error|error sending request|offline|unable to connect|dial tcp|网络错误"#){
        return Failure("网络连接失败",network:true)
    }
    if matches(#"\b50[0234]\b|service unavailable|internal server error"#){return Failure("服务暂时不可用")}
    return nil
}

func cliQuota(_ folder:String,identityOnly:Bool=false) throws -> Account{
    guard folder==codexFile || managedHome(folder),let path=codexPath() else{throw Failure("请安装 Codex CLI")}
    let p=Process(),input=Pipe(),output=Pipe()
    let dir=URL(fileURLWithPath:folder)
    p.executableURL=URL(fileURLWithPath:path)
    p.arguments=["app-server","--listen","stdio://"]
    p.currentDirectoryURL=FileManager.default.homeDirectoryForCurrentUser
    var env=cliEnvironment(path)
    env["CODEX_HOME"]=dir.path
    p.environment=env
    let started=ProcessInfo.processInfo.systemUptime
    let errors=CLIErrorReader()
    p.standardInput=input;p.standardOutput=output;p.standardError=errors.pipe
    try QuotaProcesses.shared.launch(p)
    errors.start()
    defer {QuotaProcesses.shared.release(p)}
    let timeout=DispatchWorkItem{if p.isRunning{p.terminate()}}
    DispatchQueue.global().asyncAfter(deadline:.now()+10,execute:timeout)
    defer{timeout.cancel();if p.isRunning{p.terminate()};try? input.fileHandleForWriting.close()}
    var buffer=Data()
    func rpc(_ id:Int,_ name:String,_ params:JSON) throws -> JSON {
        let message:JSON=["id":id,"method":name,"params":params]
        try input.fileHandleForWriting.write(contentsOf:JSONSerialization.data(withJSONObject:message)+Data([10]))
        while true{
            guard let i=buffer.firstIndex(of:10) else{
                let next=output.fileHandleForReading.availableData
                if next.isEmpty {
                    if ProcessInfo.processInfo.systemUptime-started>=9.9 {throw Failure("Codex 查询超时",network:true)}
                    if !p.isRunning,let reason=cliFailure(errors.text()){throw reason}
                    throw Failure("Codex CLI 未响应，请检查客户端")
                }
                guard buffer.count+next.count<4_000_000 else{throw Failure("Codex 响应格式异常")}
                buffer.append(next);continue
            }
            let line=buffer.prefix(upTo:i)
            buffer.removeSubrange(...i)
            guard let row=try? JSONSerialization.jsonObject(with:line) as? JSON,row["id"] as? Int==id else{continue}
            guard let result=row["result"] as? JSON else{
                let diagnostic=String(decoding:line,as:UTF8.self)
                throw cliFailure(diagnostic) ?? Failure("CLI 未返回额度")
            }
            return result
        }
    }
    _=try rpc(1,"initialize",["clientInfo":["name":"QuotaLens","version":"1.11.0"]])
    let info=try rpc(2,"account/read",["refreshToken":false])
    guard let user=info["account"] as? JSON,let mail=user["email"] as? String,mail.contains("@") else{throw Failure("请用 ChatGPT 登录 Codex",401)}
    if identityOnly {return Account(service:"Codex",name:mail,workspace:user["accountId"] as? String ?? "",source:folder)}
    let result=try rpc(3,"account/rateLimits/read",[:])
    guard let id=result["accountId"] as? String,!id.isEmpty else{throw Failure("请升级 Codex CLI 后重试")}
    var account=Account(service:"Codex",name:mail,workspace:id,plan:(user["planType"] as? String ?? "").capitalized,source:folder)
    account.trace("Codex CLI")
    account.addLimits(decodeCodex(result["rateLimits"] as? JSON ?? [:]),via:"Codex CLI")
    if !account.gaps.isEmpty,let byID=result["rateLimitsByLimitId"] as? JSON,let other=byID["codex"] as? JSON {
        account.trace("Codex 分项")
        account.addLimits(decodeCodex(other),via:"Codex 分项")
    }
    guard !account.limits.isEmpty else{throw Failure("Codex 未返回订阅额度")}
    account.stamp=Date()
    return account
}
func decodeCodex(_ limits:JSON)->[Limit]{
    var rows=[Limit]()
    for key in ["primary","secondary"] {
        guard let v=limits[key] as? JSON,let used=v["usedPercent"] as? Double,(0...100).contains(used),
              let mins=v["windowDurationMins"] as? Int,[300,10080].contains(mins) else{continue}
        rows.append(Limit(label:mins==300 ? "5 小时":"每周",percent:100-used,reset:(v["resetsAt"] as? Double).map{Date(timeIntervalSince1970:$0)}))
    }
    return rows
}

let cliFolders=[home+"/.local/bin","/opt/homebrew/bin","/usr/local/bin",home+"/.antigravity/bin",home+"/.npm-global/bin",home+"/.volta/bin"]
func available(_ paths:[String])->String?{paths.first{FileManager.default.isExecutableFile(atPath:$0)}}
func codexPath()->String?{available(cliPaths+cliFolders.map{$0+"/codex"})}
func agyPath()->String?{available(cliFolders.map{$0+"/agy"})}
func cliEnvironment(_ path:String)->[String:String]{
    var env=ProcessInfo.processInfo.environment
    env["PATH"]=([URL(fileURLWithPath:path).deletingLastPathComponent().path]+cliFolders+["/usr/bin","/bin","/usr/sbin","/sbin"]).joined(separator:":")
    for key in ["OPENAI_API_KEY","CODEX_API_KEY","CODEX_ACCESS_TOKEN","GEMINI_API_KEY","GOOGLE_API_KEY","CODEX_HOME"] {env.removeValue(forKey:key)}
    return env
}
let agyRoot=support+"/Antigravity/"
func managedAgy(_ value:String)->Bool{
    guard value.hasPrefix(agyRoot),UUID(uuidString:String(value.dropFirst(agyRoot.count))) != nil else{return false}
    return URL(fileURLWithPath:value).resolvingSymlinksInPath().path==value
}
func linkedAgyHomes()->[String]{
    let files=(try? FileManager.default.contentsOfDirectory(atPath:agyRoot)) ?? []
    return files.map{agyRoot+$0}.filter{managedAgy($0) && linkedIdentity($0) != nil}.sorted()
}
func linkedIdentity(_ folder:String)->String?{
    guard managedAgy(folder),let key=try? String(contentsOfFile:folder+"/.quotalens-id",encoding:.utf8),key.count==24,key.allSatisfy({$0.isHexDigit}) else{return nil}
    return key
}
func linkAgy(_ cli:String,_ folder:String) throws{
    guard managedAgy(folder) else{throw Failure("独立目录无效")}
    let mail=try agyIdentity(cli,folder)
    if let existing=linkedIdentity(folder),existing != hashID(mail){throw Failure("登录的账号与原账号不同，请使用添加账号。")}
    try hashID(mail).write(toFile:folder+"/.quotalens-id",atomically:true,encoding:.utf8)
}
func agyEnvironment(_ path:String,source:String)throws ->[String:String]{
    var env=cliEnvironment(path)
    if source != agySource {
        guard managedAgy(source) else{throw Failure("无效的独立目录")}
        env["HOME"]=source
    }
    return env
}
// Check in the same HOME as agy. Never open a credential or change the keychain list.
func checkedAgyEnvironment(_ path:String,source:String)throws ->[String:String]{
    let env=try agyEnvironment(path,source:source)
    if source != agySource {
        let attrs=try FileManager.default.attributesOfItem(atPath:source)
        guard attrs[.type] as? FileAttributeType == .typeDirectory,
              (attrs[.ownerAccountID] as? NSNumber)?.uint32Value==getuid(),
              let mode=attrs[.posixPermissions] as? NSNumber, mode.intValue & 0o077 == 0
        else { throw Failure("独立账号目录权限异常，已暂停该账号。") }
        return env
    }
    let check=Process(),pipe=Pipe()
    check.environment=env
    check.executableURL=URL(fileURLWithPath:"/usr/bin/security")
    check.arguments=["default-keychain","-d","user"]
    check.standardInput=FileHandle.nullDevice
    check.standardError=FileHandle.nullDevice
    check.standardOutput=pipe
    let failure=Failure("未找到默认钥匙串，已跳过本机默认账号。")
    do{try QuotaProcesses.shared.launch(check)}catch{throw failure}
    defer {QuotaProcesses.shared.release(check)}
    let data=pipe.fileHandleForReading.readDataToEndOfFile()
    check.waitUntilExit()
    let file=String(decoding:data,as:UTF8.self).trimmingCharacters(in:.whitespacesAndNewlines).trimmingCharacters(in:CharacterSet(charactersIn:"\""))
    guard check.terminationStatus==0,file.hasPrefix("/"),FileManager.default.isReadableFile(atPath:file) else{throw failure}
    return env
}
// agy 1.5.31 falls back to its own file store when the macOS security tool is
// unavailable. Apply the restriction only to this process tree, never globally.
func configureAgy(_ p:Process,_ path:String,_ args:[String],_ source:String)throws {
    p.environment=try checkedAgyEnvironment(path,source:source)
    if source==agySource {
        p.executableURL=URL(fileURLWithPath:path)
        p.arguments=args
        p.currentDirectoryURL=FileManager.default.homeDirectoryForCurrentUser
    }else{
        let launcher="/usr/bin/sandbox-exec"
        guard FileManager.default.isExecutableFile(atPath:launcher) else{throw Failure("系统不支持独立文件登录，已暂停此账号。")}
        let profile=#"(version 1)(allow default)(deny process-exec (literal "/usr/bin/security"))"#
        p.executableURL=URL(fileURLWithPath:launcher)
        p.arguments=["-p",profile,path]+args
        p.currentDirectoryURL=URL(fileURLWithPath:source)
    }
}
func agyOutput(_ path:String,_ args:[String],_ source:String) throws ->Data{
    let p=Process(),pipe=Pipe()
    try configureAgy(p,path,args,source)
    let started=ProcessInfo.processInfo.systemUptime
    p.standardInput=FileHandle.nullDevice
    p.standardOutput=pipe
    let diagnostics=CLIErrorReader()
    p.standardError=diagnostics.pipe
    try QuotaProcesses.shared.launch(p)
    diagnostics.start()
    defer {QuotaProcesses.shared.release(p)}
    let timeout=DispatchWorkItem{if p.isRunning {p.terminate()}}
    DispatchQueue.global().asyncAfter(deadline:.now()+18,execute:timeout)
    defer{timeout.cancel()}
    let data=pipe.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    let stderr=diagnostics.text()
    if p.terminationStatus != 0 {
        let text=stderr+"\n"+String(decoding:data.prefix(32768),as:UTF8.self)
        if let reason=cliFailure(text){throw reason}
        if ProcessInfo.processInfo.systemUptime-started>=17.9 {throw Failure("反重力查询超时",network:true)}
        throw Failure(args.first=="login" ? "登录核验失败，请检查网络或登录状态":"反重力 CLI 异常，请核对版本或网络")
    }
    return data
}
func agyIdentity(_ path:String,_ source:String=agySource)throws ->String {
    let text=String(decoding:try agyOutput(path,["login","--status"],source),as:UTF8.self)
    if let error=cliFailure(text),!text.contains("@"){throw error}
    guard let match=text.range(of:#"[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}"#,options:.regularExpression) else{throw Failure("无法确认 Google 登录账号")}
    return String(text[match]).lowercased()
}
func agyLimit(_ group:String,_ period:String,_ fraction:Double?,_ timestamp:String?)->Limit?{
    guard let f=fraction,(0...1).contains(f) else{return nil}
    let g=group.lowercased()
    let name=g.hasPrefix("gemini") ? "Gemini":g.contains("claude") && g.contains("gpt") ? "Claude / GPT":group
    let p=period.lowercased()
    let w=p.contains("weekly") || p=="7d" ? "每周":p.contains("five hour") || p.contains("5 hour") || p=="5h" ? "5 小时":period
    guard !name.isEmpty,!w.isEmpty else{return nil}
    let precise=ISO8601DateFormatter()
    precise.formatOptions=[.withInternetDateTime,.withFractionalSeconds]
    let t=timestamp.flatMap{ISO8601DateFormatter().date(from:$0) ?? precise.date(from:$0)}
    return Limit(label:name+" · "+w,percent:100*f,reset:t)
}
func agyText(_ text:String)->[Limit]{
    text.components(separatedBy:.newlines).compactMap{line in
        let fields=line.components(separatedBy:"\t")
        guard fields.count>=3,fields[2].hasSuffix("%"),let pct=Double(fields[2].dropLast()) else{return nil}
        return agyLimit(fields[0],fields[1],pct/100,fields.count>3 ? fields[3]:nil)
    }
}
func agyDecode(_ json:JSON,email:String)->Account {
    let payload=(json["command"] as? JSON)?["data"] as? JSON ?? json
    var a=Account(service:"Antigravity",name:email,plan:payload["plan_name"] as? String ?? "",source:agySource)
    a.trace("agy usage")
    for group in payload["groups"] as? [JSON] ?? [] {
        for bucket in group["buckets"] as? [JSON] ?? []{
            let f=bucket["remaining_fraction"] as? Double ?? Double(bucket["remaining_fraction"] as? String ?? "")
            if let q=agyLimit(group["name"] as? String ?? "",bucket["window"] as? String ?? bucket["name"] as? String ?? "",f,bucket["reset_time"] as? String){
                a.addLimits([q],via:"agy usage")
            }
        }
    }
    if !a.gaps.isEmpty,let text=json["response"] as? String{
        a.trace("命令文本")
        a.addLimits(agyText(text),via:"命令文本")
    }
    return a
}
func agyQuota(_ path:String,_ source:String=agySource)throws ->Account{
    let mail=try agyIdentity(path,source)
    guard source==agySource || linkedIdentity(source)==hashID(mail) else{throw Failure("账号不匹配，请重新登录",401)}
    let raw=try agyOutput(path,["usage","--json"],source)
    let json=(try? JSONSerialization.jsonObject(with:raw) as? JSON) ?? [:]
    if let error=json["error"] ?? (json["command"] as? JSON)?["error"],!(error is NSNull){
        let diagnostic=(try? JSONSerialization.data(withJSONObject:error,options:.fragmentsAllowed)) ?? raw
        throw cliFailure(String(decoding:diagnostic,as:UTF8.self)) ?? Failure("CLI 未返回额度")
    }
    var a=agyDecode(json,email:mail)
    a.source=source
    if !a.gaps.isEmpty{
        if a.limits.isEmpty,let failure=cliFailure(String(decoding:raw,as:UTF8.self)){throw failure}
        a.trace("agy usage 文本")
        do {
            let data=try agyOutput(path,["usage"],source)
            let text=String(decoding:data,as:UTF8.self)
            let extra=agyText(text)
            if extra.isEmpty,let failure=cliFailure(text){throw failure}
            a.addLimits(extra,via:"agy usage 文本")
        }catch let failure as Failure where failure.status != nil || a.limits.isEmpty {
            throw failure
        }catch {
            if a.limits.isEmpty {throw error}
        }
    }
    guard !a.limits.isEmpty else{throw Failure("未取得额度")}
    // Only the shared CLI may switch accounts externally during a normal refresh.
    if source==agySource {
        guard try agyIdentity(path,source)==mail else{throw Failure("登录已变更，请重新核对账号",401)}
    }
    a.stamp=Date()
    return a
}
struct ConnectionResult {
    var rows=[Account]()
    var errors=[String:String]()
    var problems=[String:Failure]()
}
func connectionJobs(_ selected:[String])->Set<String>{
    Set(selected.filter{$0==codexFile || $0==agySource || managedHome($0) || managedAgy($0)})
}
func checkConnections(_ folders:[String]) async ->ConnectionResult {
    let jobs=connectionJobs(folders)
    return await withTaskGroup(of:(String,Account?,Failure?).self){group in
        for job in Set(jobs) {
            group.addTask {
                do{
                    if job==agySource || managedAgy(job){
                        guard let cli=agyPath() else{throw Failure("请安装 Antigravity CLI")}
                        return (job,try agyQuota(cli,job),nil)
                    }
                    return (job,try cliQuota(job),nil)
                }catch{return (job,nil,(error as? Failure) ?? Failure("客户端不可用，请重试"))}
            }
        }
        var result=ConnectionResult()
        for await (key,a,error) in group{
            if let a=a{result.rows.append(a)}
            if let error=error{result.errors[key]=error.message;result.problems[key]=error}
        }
        return result
    }
}

func checkLoginIdentity(_ a:Account) async ->Failure? {
    await Task.detached(priority:.utility){
        do {
            if a.service=="Antigravity" {
                guard let cli=agyPath() else{return Failure("请安装 Antigravity CLI")}
                guard try agyIdentity(cli,a.source)==a.name.lowercased() else{return Failure("登录账号已变更",401)}
            }else{
                let identity=try cliQuota(a.source,identityOnly:true)
                guard identity.name.lowercased()==a.name.lowercased(),
                      identity.workspace.isEmpty || a.workspace.isEmpty || identity.workspace==a.workspace else{return Failure("账号或工作区已变更",401)}
            }
            return nil
        }catch let error as Failure {return error}
        catch {return Failure("无法运行客户端，请检查安装")}
    }.value
}
