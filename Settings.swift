import SwiftUI

struct RingNameField:View {
    @ObservedObject var model:Monitor
    let a:Account
    var body:some View {
        HStack(spacing:4){
            TextField(model.defaultName(a),text:Binding(get:{model.subscription(a).tag},set:{model.rename(a,$0)}))
                .textFieldStyle(.plain).accessibilityLabel("悬浮球名称").help(model.tag(a))
            if !model.subscription(a).tag.isEmpty {
                Button{model.rename(a,"")}label:{Image(systemName:"xmark.circle.fill").foregroundStyle(.secondary)}
                    .buttonStyle(.plain).help("清空名称，恢复默认")
            }
        }.padding(.horizontal,8).frame(height:27).background(panelSurface,in:RoundedRectangle(cornerRadius:7))
        .overlay(RoundedRectangle(cornerRadius:7).stroke(model.ink(a).opacity(0.4)))
    }
}

struct Customize:View {
    @ObservedObject var model:Monitor
    let a:Account
    var state:Subscription{model.subscription(a)}
    func flag(_ key:WritableKeyPath<Subscription,Set<String>>,_ label:String,_ inverse:Bool=false)->Binding<Bool>{
        Binding(get:{state[keyPath:key].contains(label) != inverse},set:{value in
            model.save(a){s in
                if value != inverse {s[keyPath:key].insert(label)}else{s[keyPath:key].remove(label)}
            }
        })
    }
    var body:some View{
        VStack(alignment:.leading,spacing:12){
            Divider()
            HStack{
                Text("悬浮球名称").font(.callout)
                RingNameField(model:model,a:a)
                Button("全部重置"){
                    model.settings.removeValue(forKey:a.id)
                    prefs.set(try? JSONEncoder().encode(model.settings),forKey:"subscriptionSettings")
                    model.status()
                }.controlSize(.small)
            }
            HStack(spacing:4){
                ForEach(palette.indices,id:\.self){i in
                    Button{model.save(a){$0.tint=i}} label:{
                        Circle().fill(palette[i]).frame(width:21,height:21).overlay{
                            if state.tint==i {Image(systemName:"checkmark").font(.caption.bold()).foregroundStyle(.white)}
                        }
                    }.buttonStyle(.plain)
                }
            }
            Grid(alignment:.leading,horizontalSpacing:7,verticalSpacing:10){
                GridRow{Text("额度项目");Text("剩余");Text("列表");Text("球").foregroundStyle(mint);Text("颜色")}.font(.caption).foregroundStyle(.secondary)
                ForEach(a.choices+state.rings.subtracting(a.choices).sorted(),id:\.self){label in
                    GridRow {
                        Text(label).font(.system(size:11.5)).fixedSize(horizontal:false,vertical:true).frame(maxWidth:.infinity,alignment:.leading)
                        Text(a.live ? a.limits.first{$0.label==label}?.value ?? "—":"—")
                            .font(.caption.monospacedDigit()).foregroundStyle(model.ink(a,label)).fixedSize()
                        Toggle("列表 "+label,isOn:flag(\.hidden,label,true)).labelsHidden()
                        Toggle("悬浮球 "+label,isOn:flag(\.rings,label))
                            .labelsHidden().tint(mint)
                            .disabled(state.rings.count==1 && state.rings.contains(label))
                            .help("至少保留一项。多选后自动显示剩余比例最低的额度。")
                        Menu{
                            Button("跟随订阅"){model.save(a){$0.colors[label]=nil}}
                            ForEach(palette.indices,id:\.self){i in
                                Button(["青绿","紫色","蓝色","橙色","粉色","青色","靛蓝","红色","绿色","黄色"][i]){model.save(a){$0.colors[label]=i}}
                            }
                        } label:{Text("   ")}.menuStyle(.borderlessButton).frame(width:32).overlay(alignment:.leading){Circle().fill(model.ink(a,label)).frame(width:12,height:12).allowsHitTesting(false)}.help("设置"+label+"的颜色")
                    }
                }
            }.toggleStyle(.checkbox)
            if state.rings.count>1 {
                HStack{
                    Label("自动显示最低",systemImage:"arrow.down.circle.fill").foregroundStyle(mint)
                    Spacer()
                    Text("已选 \(state.rings.count) 项")
                }.font(.caption.bold())
            }
            AccountAlerts(model:model,account:a)
            Text("「球」单选固定显示，多选自动显示剩余比例最低的一项。列表独立设置。").font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
        }
    }
}
// The contour meets the screen edge tangentially on either side of the stack.
struct DockContour:Shape {
    let left:Bool
    let span:CGFloat
    var lift:CGFloat=0
    var animatableData:CGFloat {
        get {lift}
        set {lift=newValue}
    }
    func path(in r:CGRect)->Path {
        // The first and last ring centers stay fixed as the screen-side curves
        // retract. Both outer quadrants are circular throughout the transition.
        let w=r.width,c=(r.height-span)/2
        guard w>1,c>=w/2 else{return Path()}
        let t=min(1,max(0,lift))
        let mid=w/2,radius=mid-0.5,k=radius*0.55228475
        let y=c-radius
        func point(_ x:CGFloat,_ y:CGFloat)->CGPoint {
            CGPoint(x:left ? r.maxX-x:r.minX+x,y:r.minY+y)
        }
        let edge=point(w-0.5*t,c*t)
        let a=point(w-0.5*t,y*0.93*(1-t)+(c-k)*t)
        let b=point(mid+w*(18.0/74)*(1-t)+k*t,y)
        let tip=point(mid,y)
        let d=point(mid-k,y)
        let e=point(0.5,c-k)
        let inner=point(0.5,c)
        func mirror(_ pt:CGPoint)->CGPoint {CGPoint(x:pt.x,y:r.minY+r.maxY-pt.y)}
        var path=Path()
        path.move(to:edge)
        path.addCurve(to:tip,control1:a,control2:b)
        path.addCurve(to:inner,control1:d,control2:e)
        path.addLine(to:mirror(inner))
        path.addCurve(to:mirror(tip),control1:mirror(e),control2:mirror(d))
        path.addCurve(to:mirror(edge),control1:mirror(b),control2:mirror(a))
        path.closeSubpath()
        return path
    }
}
extension Monitor {
    var dockShape:DockContour {
        let span=CGFloat(max(0,min(rings.count,capacity)-1))*DockSizing.step*scale
        return DockContour(left:left,span:span,lift:orbDetached ? 1:0)
    }
}
struct Orb:View {
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    @ObservedObject var model:Monitor
    var body:some View {
        if model.tucked {
            Capsule().fill(panelSurface)
                .overlay(Capsule().strokeBorder(Color.primary.opacity(0.22),lineWidth:0.7))
                .overlay(Capsule().fill(mint).frame(width:3,height:26))
                .accessibilityLabel("移入显示悬浮球")
        }else{
            expanded.opacity(model.dimmed ? 0.48:1)
                .animation(reduceMotion ? nil:.easeInOut(duration:model.dimmed ? 0.40:0.12),value:model.dimmed)
        }
    }
    var expanded:some View{
        let all=model.rings
        let offset=min(model.page,max(0,all.count-model.capacity))
        let shell=model.dockShape
        let size=DockSizing.size(count:min(all.count,model.capacity),scale:model.scale)
        return VStack(spacing:DockSizing.gap*model.scale){
            ForEach(Array(all.dropFirst(offset).prefix(model.capacity))){ring in
                RingView(ring:ring,showLock:model.exhaustionLock,pulse:model.resetPulse && !reduceMotion && !model.orbDetached).scaleEffect(model.scale).frame(width:model.diameter,height:model.diameter).shadow(color:.black.opacity(0.22),radius:2,y:2)
            }
        }.frame(width:size.width,height:size.height)
        .background(shell.fill(panelSurface))
        .overlay(alignment:model.left ? .topLeading:.topTrailing){
            if model.seasonal && !model.orbDetached {
                SeasonMark(season:model.season,size:10*model.scale)
                    .padding(.top,18*model.scale).padding(.horizontal,4*model.scale)
            }
        }
        .overlay(shell.stroke(.primary.opacity(0.25),lineWidth:0.7).allowsHitTesting(false))
    }
}
struct RingView:View {
    let ring:Ring
    var showLock=true
    var pulse=false
    var fraction:CGFloat{CGFloat((ring.quota?.percent ?? 0)/100)}
    var a11y:String{[ring.badge,ring.account.name,ring.label,ring.quota?.value ?? "未返回"].joined(separator:" ")}
    var ringText:some View {
                    VStack(spacing:0){
                        Text(ring.badge).font(.system(size:10.5,weight:.semibold,design:.rounded)).foregroundStyle(.primary.opacity(0.94)).lineLimit(1).minimumScaleFactor(0.78).truncationMode(.tail).frame(width:40)
                        HStack(spacing:2) {
                            if showLock && ring.exhausted {
                                Image(systemName:"lock.fill").font(.system(size:9,weight:.medium)).foregroundStyle(ring.color)
                            }
                            Text(ring.quota?.value ?? "—").font(.system(size:15,weight:.bold,design:.rounded)).monospacedDigit()
                        }
                        Text(ring.period).font(.system(size:10,weight:.bold)).foregroundStyle(ring.temporary ? ring.color:Color.primary.opacity(0.9))
                    }.frame(width:42).lineLimit(1).minimumScaleFactor(0.6).foregroundStyle(.primary)
    }
    var body:some View{
                ZStack{
                    Circle().fill(panelSurface)
                    Circle().stroke(ring.color.opacity(0.19),lineWidth:3.5).padding(4)
                    Circle().trim(from:0,to:fraction).stroke(LinearGradient(colors:[ring.color.opacity(0.82),ring.color,ring.color.opacity(0.94)],startPoint:.leading,endPoint:.trailing),style:StrokeStyle(lineWidth:3.5,lineCap:.round)).rotationEffect(.degrees(-90)).padding(4)
                    if pulse,let reset=ring.quota?.reset,let stamp=ring.account.stamp {
                        // Only wake at the two boundaries. Render frames solely while the pulse is visible.
                        let end=min(reset,stamp+PollPolicy.background+60)
                        TimelineView(.explicit([Date(),reset-1799,end].sorted())){tick in
                            if ring.isNearReset(at:tick.date) {
                                TimelineView(.animation(minimumInterval:1.0/12.0)){clock in
                                    let wave=(1-cos(clock.date.timeIntervalSinceReferenceDate*2*Double.pi/5.6))/2
                                    Circle().stroke(ring.color.opacity(0.12+0.42*wave),lineWidth:2.2)
                                        .padding(1.3+wave).allowsHitTesting(false)
                                }
                            }
                        }
                    }
                    ringText
                }.frame(width:64,height:64).accessibilityLabel(a11y)
    }
}

extension Account {
    var originLabel:String{
        if !live{return "上次记录 · 未实时更新"}
        if source==agySource{return "Antigravity CLI · 默认账号"}
        if managedAgy(source){return "Antigravity CLI · 独立登录"}
        if source==codexFile{return "Codex CLI · 默认账号"}
        return "Codex CLI · 独立登录"
    }
}

struct GlobalSettings:View {
    @ObservedObject var model:Monitor
    let compact:Bool
    let done:()->Void
    private func orbOption(_ title:String,_ binding:Binding<Bool>)->some View{
        Toggle(isOn:binding){
            Text(title).frame(maxWidth:.infinity,alignment:.leading).fixedSize(horizontal:false,vertical:true)
        }.toggleStyle(.switch).tint(mint)
    }
    var sample:Ring{
        model.rings.first ?? Ring(account:Account(service:"Codex",name:"预览",limits:[Limit(label:"5 小时",percent:75,reset:nil)],stamp:Date()),label:"5 小时",color:mint,badge:"示例")
    }
    var body:some View {
        VStack(alignment:.leading,spacing:13){
            HStack{
                Text("全局设置").font(.headline)
                Spacer()
                Button("完成",action:done).controlSize(.small)
            }
            AppearanceControls(model:model)
            SystemControls()
            BubbleControls(model:model,selection:compact ? 0:1)
            VStack(alignment:.leading,spacing:12){
                Toggle(isOn:$model.orbEnabled){
                    VStack(alignment:.leading,spacing:3){
                        Text("启用贴边悬浮球").fontWeight(.medium)
                        Text("圆环与外框等比例缩放").font(.caption).foregroundStyle(.secondary)
                    }.frame(maxWidth:.infinity,alignment:.leading)
                }.toggleStyle(.switch).tint(mint)
                Divider()
                Group{
                    orbOption("悬停预览与重置倒计时",$model.hoverEnabled)
                    orbOption("滚轮临时切换额度",$model.scrollPreview)
                    orbOption("额度耗尽显示锁",$model.exhaustionLock)
                    orbOption("重置前 30 分钟呼吸提示",$model.resetPulse)
                    orbOption("移开后自动淡化",$model.idleFade).disabled(model.autoTuck)
                    orbOption("移开后收至屏幕边缘",$model.autoTuck)
                    orbOption("全屏时隐藏悬浮球",$model.hideInFullScreen)
                }.disabled(!model.orbEnabled)
                if model.scrollPreview {
                    Text("滚动圆环查看其他额度，移开或停滚 3 秒后恢复。按住 ⌥ 滚动可翻页。")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                }
                if model.autoTuck {
                    Text("贴边收起时暂停自动淡化。").font(.caption).foregroundStyle(.secondary)
                }
                if model.autoTuck || model.hideInFullScreen {
                    Text("移至边缘短条即可展开。全屏隐藏仅作用于悬浮球所在的屏幕。")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                }
                Divider()
                HStack(spacing:10){
                    RingView(ring:sample,showLock:model.exhaustionLock).scaleEffect(model.scale).frame(width:90,height:92)
                    VStack(alignment:.leading,spacing:8){
                        HStack{
                            Text("整体大小")
                            Spacer()
                            Text("\(Int(model.diameter)) pt").monospacedDigit().foregroundStyle(.secondary)
                        }
                        Slider(value:$model.diameter,in:44...88,step:2).tint(mint).accessibilityLabel("悬浮球整体大小")
                        HStack{
                            Button("小"){model.diameter=48}
                            Button("默认"){model.diameter=64}
                            Button("大"){model.diameter=80}
                        }.controlSize(.small)
                    }
                }
                Divider()
                Toggle(isOn:$model.manualOnly){
                    Text("仅手动刷新").fontWeight(.medium)
                        .frame(maxWidth:.infinity,alignment:.leading)
                }.toggleStyle(.switch).tint(mint)
                Text(model.manualOnly ? "已关闭定时查询和重置补查。点面板顶部的刷新按钮更新额度。":"客户端在前台时每 3 分钟刷新，后台每 15 分钟刷新。锁屏、休眠时暂停。打开面板时只更新过期缓存。")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            }.padding(14).oledCard(16)
            NotificationSettings(model:model)
            VStack(alignment:.leading,spacing:4){
                Text("悬浮球名称与顺序").font(.headline)
                Text("拖动左侧圆环排序。名称留空时使用默认值。").font(.caption).foregroundStyle(.secondary)
            }
            VStack(spacing:10){
                AccountStack(model:model,accounts:model.visible,cards:false){a in
                    HStack(spacing:10){
                        if let ring=model.rings.first(where:{$0.account.id==a.id}){
                            RingView(ring:ring,showLock:model.exhaustionLock).scaleEffect(0.87).frame(width:56,height:56).padding(.leading,model.visible.count>1 ? 14:0)
                        }
                        VStack(alignment:.leading,spacing:3){
                            Text(a.name).lineLimit(1).truncationMode(.middle).font(.callout).help(a.name)
                            RingNameField(model:model,a:a)
                            Text(a.originLabel).font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
                        }
                        Spacer(minLength:0)
                        Text(a.live ? "在线":"离线").foregroundStyle(a.live ? mint:.secondary).font(.caption)
                    }
                }
                if model.visible.isEmpty {Text("暂无可见账号").foregroundStyle(.secondary)}
            }.padding(14).frame(maxWidth:.infinity,alignment:.leading).oledCard(16)
            Text("更改自动保存。右键菜单栏图标也可开关悬浮球。").font(.caption).foregroundStyle(.secondary)
            Divider()
            VStack(alignment:.leading,spacing:6){
                Button(role:.destructive){model.openUninstaller()} label:{
                    Label("卸载并清除数据…",systemImage:"trash").foregroundStyle(.red)
                }.buttonStyle(.plain)
                Text("确认后将清除独立登录、缓存和偏好设置，保留默认账号与原客户端。").font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            }
        }.padding(.horizontal,15).padding(.bottom,14)
    }
}

struct Connect:View {
    @ObservedObject var model:Monitor
    var done:()->Void
    func provider(_ google:Bool)->some View{
        let name=google ? "Antigravity":"Codex"
        let ready=google ? model.installedAgy:model.installedCodex
        let color=google ? violet:mint
        let accounts=model.rows.filter{$0.service==name}
        let active = !accounts.isEmpty
        let state = !ready ? "未安装":active ? "已添加 \(accounts.count) 个":model.lookingFor==name && model.busy ? "查找中":"未添加"
        return VStack(alignment:.leading,spacing:11){
            HStack(spacing:9) {
                ProviderIcon(service:name,light:model.lightTheme)
                Text(name).font(.headline)
                Spacer()
                Text(state).font(.caption.bold()).foregroundStyle(active ? mint:.secondary)
            }
            ForEach(accounts){a in
                HStack{
                    Circle().fill(a.live ? mint:Color.orange).frame(width:6,height:6)
                    Text(a.name).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    if !a.live && (managedAgy(a.source) || managedHome(a.source)){
                        Button("重登"){model.signIn(a.source,google:google)}.controlSize(.small)
                    }
                    Button("移除"){model.remove(a.source)}.controlSize(.small)
                }.font(.callout)
                if let error=model.failures[a.source]{Text(error).font(.caption).foregroundStyle(.orange)}
            }
            if !ready {
                Button("查看官方安装指南 ↗"){model.install(google)}
            }else{
                Text(google ? "每个 Google 账号独立登录，凭据由官方 CLI 保存在本机专属目录。已有账号可从本机选择。":"可使用 ChatGPT 登录独立账号，或手动选择本机已登录的 Codex 账号。")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                HStack{
                    Button("登录新账号"){model.signIn(google:google,independent:google)}.buttonStyle(.borderedProminent).tint(color)
                    Button(model.lookingFor==name ? "收起候选账号":"选择本机账号"){model.discover(google)}
                }.disabled(model.login || model.busy)
                if model.lookingFor==name{
                    ForEach(model.candidates){a in
                        Divider()
                        HStack{
                            VStack(alignment:.leading){
                                Text(a.name).lineLimit(1).truncationMode(.middle)
                                Text(a.originLabel+(a.workspace.isEmpty ? "":" · "+String(a.workspace.suffix(5)))).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("添加"){model.addSelected(a)}.controlSize(.small)
                        }
                    }
                }
            }
        }.padding(14).frame(maxWidth:.infinity,alignment:.leading).oledCard(16)
    }
    var body:some View {
        VStack(alignment:.leading,spacing:12){
            HStack{
                Text("添加账号").font(.system(size:18,weight:.bold))
                Spacer()
                Button("检查客户端"){model.clearSearch();model.installedCodex=codexPath() != nil;model.installedAgy=agyPath() != nil}.disabled(model.busy || model.login)
            }
            if model.previousLists.isEmpty {
                Text(model.rows.isEmpty ? "尚未添加账号。仅显示你手动添加的账号。":"移除后会停止监控，不会退出官方客户端。").foregroundStyle(.secondary).font(.callout).fixedSize(horizontal:false,vertical:true)
                provider(false)
                provider(true)
            }else{
                RestoreAccounts(model:model)
            }
            if !model.notice.isEmpty {Text(model.notice).font(.callout).foregroundStyle(.secondary)}
            if model.login{Button("取消登录"){model.cancelLogin()}}
            if !model.hidden.isEmpty {Button("恢复隐藏账号"){model.unhide()}}
            HStack{Text("登录由官方客户端处理").foregroundStyle(.secondary).font(.caption);Spacer()
                Button(model.rows.contains{$0.live} ? "查看额度":"稍后设置",action:done)}
        }.padding(.horizontal,16).padding(.bottom,14).onDisappear{model.clearSearch()}
    }
}

struct BubbleControls:View {
    @ObservedObject var model:Monitor
    @State var selection:Int
    let titles=["菜单气泡","悬浮窗"]
    var panel:Binding<PanelSizing>{selection==0 ? $model.sizing.menu:$model.sizing.floating}
    func control(_ label:String,_ value:Binding<Double>,_ range:ClosedRange<Double>,step:Double=1)->some View {
        HStack(spacing:9){
            Text(label).frame(width:61,alignment:.leading)
            Slider(value:value,in:range,step:step).tint(mint).accessibilityLabel(label)
            Text("\(Int(value.wrappedValue)) pt").monospacedDigit().foregroundStyle(mint).frame(width:45,alignment:.trailing)
        }.font(.system(size:12))
    }
    func apply(_ narrow:Bool){
        panel.wrappedValue=narrow ? PanelSizing(width:312,gap:17):(selection==0 ? .menu:.floating)
    }
    var body:some View {
        VStack(alignment:.leading,spacing:12){
            HStack{
                Text("气泡尺寸").font(.headline)
                Spacer()
                Button("窄长"){apply(true)}.foregroundStyle(mint)
                Button("恢复默认"){apply(false)}
            }.controlSize(.small).buttonStyle(.plain)
            HStack(spacing:2){
                ForEach(titles.indices,id:\.self){i in
                    Button{selection=i}label:{
                        Text(titles[i]).font(.system(size:11.5,weight:.medium)).lineLimit(1).minimumScaleFactor(0.88)
                            .frame(maxWidth:.infinity,minHeight:25)
                            .foregroundStyle(selection==i ? mint:.primary.opacity(0.8))
                            .background(selection==i ? mint.opacity(0.15):.clear,in:RoundedRectangle(cornerRadius:6))
                            .contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityAddTraits(selection==i ? .isSelected:[])
                }
            }.padding(3).oledCard(9)
            control("气泡宽度",panel.width,304...440,step:4)
            control("额度行距",panel.gap,6...22)
            HStack(spacing:12){
                preview.frame(width:84,height:86)
                Text("宽度和行距单独保存。高度随账号数量变化，超出屏幕时可滚动。")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            }
        }.padding(13).oledCard()
    }
    var preview:some View {
        let layout=panel.wrappedValue
        return VStack(spacing:layout.gap*0.25){
            ForEach(0..<3,id:\.self){i in
                VStack(alignment:.leading,spacing:3){
                    Capsule().fill(.primary.opacity(0.8)).frame(width:19,height:2)
                    Capsule().fill([mint,violet,Color.cyan][i]).frame(height:2)
                }.padding(4).oledCard(4)
            }
        }.padding(5).frame(width:layout.width*0.18).oledCard(7)
    }
}

private struct RestoreAccounts:View {
    @ObservedObject var model:Monitor
    func label(_ a:Account,_ saved:ManualRoster)->String {
        var value=a.service+" · "+a.name
        if !a.workspace.isEmpty {value+=" · "+String(a.workspace.suffix(5))}
        if saved.hidden.contains(a.id){value+="（已隐藏）"}
        return value
    }
    var body:some View {
        Text("发现多份旧版账号列表，请选一份继续监控。").fixedSize(horizontal:false,vertical:true)
        ForEach(model.previousLists.indices,id:\.self){i in
            let saved=model.previousLists[i]
            if !saved.accounts.isEmpty{
                VStack(alignment:.leading,spacing:6){
                    ForEach(saved.accounts){a in
                        Text(label(a,saved)).font(.caption).fixedSize(horizontal:false,vertical:true)
                    }
                    Button("恢复这份列表"){model.restoreRoster(saved)}
                }.padding(12).frame(maxWidth:.infinity,alignment:.leading).oledCard()
            }
        }
        Button("从空列表开始"){model.restoreRoster(ManualRoster())}
    }
}

struct AppearanceControls:View {
    @ObservedObject var model:Monitor
    @Environment(\.accessibilityReduceMotion) private var reduced
    var body:some View{
        VStack(alignment:.leading,spacing:12){
            Picker("外观",selection:$model.appearanceMode){
                Text("纯黑").tag(0)
                Text("纯白").tag(1)
                Text("跟随系统").tag(2)
            }.pickerStyle(.segmented)
            Divider()
            Toggle(isOn:$model.seasonal){
                HStack{
                    SeasonMark(season:model.season,size:14)
                    Text("季节装饰")
                    Spacer()
                    Text(model.season.title+"季").font(.caption).foregroundStyle(.secondary)
                }
            }.toggleStyle(.switch)
            if model.seasonal {
                Toggle(isOn:$model.seasonalMotion){
                    Text("面板轻动效").frame(maxWidth:.infinity,alignment:.leading)
                }.toggleStyle(.switch).disabled(reduced)
                if reduced {
                    Text("系统已开启减少动态效果，仅显示季节图标。").font(.caption).foregroundStyle(.secondary)
                }else if model.seasonalMotion {
                    Picker("强度",selection:$model.motionLevel){
                        ForEach(MotionLevel.allCases,id:\.self){level in Text(level.title).tag(level)}
                    }.pickerStyle(.segmented)
                }
                Text("按本机日期自动换季。悬浮球仅显示小图标。").font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            }
        }.padding(14).oledCard(16).tint(mint)
    }
}
