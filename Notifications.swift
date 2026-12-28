import SwiftUI
import UserNotifications

@MainActor final class NotificationBridge:NSObject,UNUserNotificationCenterDelegate {
    private weak var model:Monitor?
    private var asking:Task<AlertPermission,Never>?
    func install(_ monitor:Monitor){
        guard Bundle.main.bundleURL.pathExtension=="app" else{return}
        model=monitor
        UNUserNotificationCenter.current().delegate=self
        monitor.checkPermission={ [weak self] request in
            Task { _=await self?.authorization(request:request) }
        }
        monitor.deliver={ [weak self] title,id,events in
            self?.post(title,id,events.map(\.message).joined(separator:"\n"))
        }
        monitor.testNotification={ [weak self] in self?.post("QuotaLens",nil,"测试通知 · 额度提醒已开启。") }
    }
    private func authorization(request:Bool) async ->AlertPermission{
        if let asking {return await asking.value}
        let center=UNUserNotificationCenter.current()
        let status=await center.notificationSettings().authorizationStatus
        if let asking {return await asking.value}
        let result:AlertPermission
        switch status{
        case .authorized,.provisional:result = .allowed
        case .denied:result = .denied
        case .notDetermined where request:
            let task=Task<AlertPermission,Never>{
                do{return try await center.requestAuthorization(options:[.alert]) ? .allowed:.denied}
                catch{return .failed}
            }
            asking=task
            result=await task.value
            asking=nil
        default:result = .unknown
        }
        model?.permission=result
        return result
    }
    private func post(_ title:String,_ id:String?,_ message:String){
        Task {
            guard await authorization(request:true) == .allowed,let model,model.alertsEnabled,!model.stopping else{return}
            if let id,!model.visible.contains(where:{$0.id==id}) {return}
            let content=UNMutableNotificationContent()
            content.title=title
            content.body=message
            content.threadIdentifier=id ?? "test"
            let request=UNNotificationRequest(identifier:UUID().uuidString,content:content,trigger:nil)
            do{try await UNUserNotificationCenter.current().add(request)}
            catch{model.permission = .failed}
        }
    }
    nonisolated func userNotificationCenter(_ center:UNUserNotificationCenter,willPresent notification:UNNotification,
                                withCompletionHandler completionHandler:@escaping (UNNotificationPresentationOptions)->Void){
        completionHandler([.banner,.list])
    }
}

struct AlertChoices:View {
    @Binding var selection:Set<AlertKind>
    var body:some View{
        VStack(alignment:.leading,spacing:8){
            ForEach(AlertKind.allCases,id:\.self){kind in
                Toggle(kind.title,isOn:Binding(get:{selection.contains(kind)},set:{on in
                    var next=selection
                    if on {next.insert(kind)}else{next.remove(kind)}
                    selection=next
                }))
            }
        }.toggleStyle(.checkbox).font(.callout)
    }
}
struct AccountAlerts:View {
    @ObservedObject var model:Monitor
    let account:Account
    var options:Set<AlertKind>? {model.subscription(account).alerts}
    var body:some View{
        DisclosureGroup {
            VStack(alignment:.leading,spacing:10){
                Toggle("跟随全局设置",isOn:Binding(get:{options==nil},set:{follow in
                    model.save(account){$0.alerts=follow ? nil:model.alertDefaults}
                })).toggleStyle(.switch).controlSize(.small).tint(mint)
                if options != nil {
                    AlertChoices(selection:Binding(get:{options ?? model.alertDefaults},set:{value in
                        model.save(account){$0.alerts=value}
                    }))
                }
                if !model.alertsEnabled {Text("全局通知已关闭").foregroundStyle(.secondary).font(.caption)}
            }.frame(maxWidth:.infinity,alignment:.leading).padding(.top,6)
        } label:{
            HStack{
                Label("订阅通知",systemImage:"bell").font(.callout)
                Spacer()
                Text(options.map{$0.isEmpty ? "静音":"自定义 · "+String($0.count)} ?? "跟随全局")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}
struct NotificationSettings:View {
    @ObservedObject var model:Monitor
    var body:some View{
        VStack(alignment:.leading,spacing:10){
            Toggle(isOn:$model.alertsEnabled){
                Label("额度通知",systemImage:"bell.badge").font(.headline).frame(maxWidth:.infinity,alignment:.leading)
            }.toggleStyle(.switch).tint(mint)
            if model.alertsEnabled {
                HStack{
                    switch model.permission {
                    case .allowed:
                        Text("系统已允许").foregroundStyle(.secondary)
                        Spacer()
                        Button("发送测试通知"){model.testNotification()}
                    case .unknown:
                        Text("需允许系统通知")
                        Spacer()
                        Button("请求授权"){model.checkPermission(true)}
                    case .denied,.failed:
                        Text(model.permission == .denied ? "系统通知已关闭":"通知发送失败").foregroundStyle(.orange)
                        Spacer()
                        Button("系统设置"){
                            if let url=URL(string:"x-apple.systempreferences:com.apple.Notifications-Settings.extension"){NSWorkspace.shared.open(url)}
                        }
                    }
                }.font(.caption).controlSize(.small)
                Divider()
                AlertChoices(selection:$model.alertDefaults)
                Text("同一额度每周期各提醒一次。可在订阅设置里单独调整，已隐藏账号静音。")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            }
        }.padding(14).oledCard(16).onAppear{model.checkPermission(false)}
    }
}
