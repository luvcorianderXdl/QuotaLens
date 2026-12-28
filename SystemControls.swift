import SwiftUI
import Network
import SystemConfiguration
import ServiceManagement

// NWPathMonitor covers link changes. A proxy toggle can leave the network path intact.
@MainActor final class SystemChanges {
    private let path=NWPathMonitor()
    private var appearance:NSKeyValueObservation?
    private var proxyTimer:Timer?
    private var proxy:NSDictionary?
    private var route:String?
    private var pending:Task<Void,Never>?
    private weak var model:Monitor?

    func start(_ model:Monitor){
        self.model=model
        appearance=NSApp.observe(\.effectiveAppearance,options:[.new]){ [weak model] _,_ in
            Task { @MainActor in model?.syncAppearance() }
        }
        model.syncAppearance()
        path.pathUpdateHandler={ [weak self] state in
            let online=state.status != .unsatisfied
            let signature=state.availableInterfaces.filter{state.usesInterfaceType($0.type)}.map(\.name).sorted().joined(separator:",")
            Task { @MainActor in self?.changed(online,signature) }
        }
        path.start(queue:DispatchQueue(label:"QuotaLens.network",qos:.utility))
        proxy=SCDynamicStoreCopyProxies(nil) as NSDictionary?
        proxyTimer=Timer.scheduledTimer(withTimeInterval:5,repeats:true){[weak self] _ in
            Task { @MainActor in self?.checkProxy() }
        }
        proxyTimer?.tolerance=1
    }
    private func changed(_ online:Bool,_ signature:String){
        guard let model,!model.stopping else{return}
        let switched=route != nil && route != signature
        route=signature
        if !online {pending?.cancel();model.networkChanged(available:false)}
        else if switched || model.offline {scheduleRecovery()}
    }
    private func checkProxy(){
        let latest=SCDynamicStoreCopyProxies(nil) as NSDictionary?
        if latest != proxy {
            proxy=latest
            if path.currentPath.status == .satisfied {scheduleRecovery()}
        }
    }
    private func scheduleRecovery(){
        pending?.cancel()
        pending=Task { [weak self] in
            do{try await Task.sleep(for:.seconds(2))}catch{return}
            self?.model?.networkChanged(available:true,routeChanged:true)
        }
    }
    func stop(){
        path.cancel();pending?.cancel();proxyTimer?.invalidate()
        appearance?.invalidate()
    }
}

enum Startup {
    static var installed:Bool{
        let bundle=Bundle.main.bundleURL
        let directory=bundle.deletingLastPathComponent().standardizedFileURL.path
        return bundle.pathExtension=="app" && ["/Applications",home+"/Applications"].contains(directory)
    }
    static func unregister()throws{
        let app=SMAppService.mainApp
        if app.status == .enabled || app.status == .requiresApproval {try app.unregister()}
    }
}
struct SystemControls:View {
    @State private var launch=false
    @State private var approval=false
    @State private var failure=false
    private func readStatus(){
        guard Startup.installed else{return}
        let status=SMAppService.mainApp.status
        launch=status == .enabled || status == .requiresApproval
        approval=status == .requiresApproval
    }
    private func change(_ on:Bool){
        failure=false
        do{
            if on {try SMAppService.mainApp.register()}
            else {try Startup.unregister()}
        }catch{failure=true}
        readStatus()
    }
    var body:some View {
        VStack(alignment:.leading,spacing:10){
            Toggle(isOn:Binding(get:{launch},set:change)){
                Label("登录 Mac 时启动",systemImage:"power").frame(maxWidth:.infinity,alignment:.leading)
            }.toggleStyle(.switch).tint(mint).disabled(!Startup.installed)
            if !Startup.installed {
                Text("将应用移至“应用程序”并从那里启动后可开启。").font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            }else if approval || failure {
                Text(approval ? "请在系统设置中允许此登录项。":"设置失败，请检查 macOS 登录项。").font(.caption).foregroundStyle(.orange)
                Button("查看登录项"){SMAppService.openSystemSettingsLoginItems()}.controlSize(.small)
            }
            Divider()
            DisclosureGroup {
                VStack(alignment:.leading,spacing:9){
                    ForEach(Self.notes,id:\.version){item in
                        Text(item.version).bold().foregroundStyle(mint)
                        Text(item.description).fixedSize(horizontal:false,vertical:true)
                    }
                }.font(.caption).frame(maxWidth:.infinity,alignment:.leading).padding(.top,6)
            }label:{
                HStack{
                    Text("版本更新日志")
                    Spacer()
                    Text(Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "1.11.0").foregroundStyle(.secondary).monospacedDigit()
                }
            }
        }.padding(14).oledCard(16)
        .onAppear{readStatus()}
        .onReceive(NotificationCenter.default.publisher(for:NSApplication.didBecomeActiveNotification)){_ in readStatus()}
    }
    static let notes:[(version:String,description:String)]=[
        ("1.11.0","网络恢复重试、单账号刷新、登录检查和错误分类。新增模型统计、缓存命中率、用量排行与账号归属率。支持跟随系统外观及登录启动。"),
        ("1.10.0","新增悬浮球淡化、滚轮切换、耗尽锁、重置提示和订阅通知。"),
        ("1.9.3","移除剩余额度趋势，区分未归属与已隐藏账号用量。"),
        ("1.9.2","更新 Codex 和 Antigravity 工具图标。"),
        ("1.9.1","补全本机用量记录，支持按天指定反重力会话归属。")
    ]
}

struct AccountHealth:View {
    @ObservedObject var model:Monitor
    let a:Account
    var disabled:Bool{model.busy || model.login || model.offline || a.waitingForLimit}
    var body:some View {
        VStack(alignment:.leading,spacing:5){
            HStack(spacing:6){
                if model.refreshing.contains(a.source) || model.checkingID==a.id {
                    ProgressView().controlSize(.mini)
                    Text(model.checkingID==a.id ? "核对登录中":"刷新中")
                }else{
                    let stamp=a.stamp.map{timeText($0,Calendar.current.isDateInToday($0) ? "HH:mm:ss":"M/d HH:mm")} ?? "暂无"
                    Text((a.live ? "上次成功 ":"历史记录 ")+stamp).monospacedDigit().lineLimit(1)
                }
                Spacer(minLength:2)
                if a.delay?.auth==true {
                    Button("重新登录"){model.signIn(a.source,google:a.service=="Antigravity")}.help(a.source==codexFile || a.source==agySource ? "将打开本机默认客户端登录":"重新授权此独立账号").disabled(model.busy || model.login || model.offline || a.waitingForLimit)
                }
                Button{model.refresh(only:a.source)}label:{
                    Label("刷新",systemImage:"arrow.clockwise")
                }.disabled(disabled).help(a.waitingForLimit ? "限流等待期内无法刷新":"仅刷新这个账号")
            }.buttonStyle(.plain).foregroundStyle(.secondary)
            if !a.live {
                Text(a.issue.isEmpty ? "缓存已过期，等待刷新":a.issue.replacingOccurrences(of:" · 历史记录",with:""))
                    .foregroundStyle(.orange).fixedSize(horizontal:false,vertical:true)
            }
            if let state=model.identityStatus[a.id],!a.issue.hasPrefix(state) {
                Text(state).fixedSize(horizontal:false,vertical:true).foregroundStyle(.secondary)
            }
        }.font(.caption)
    }
}
extension Account {
    var waitingForLimit:Bool{delay?.limited==true && (delay?.until ?? .distantPast)>Date()}
}
