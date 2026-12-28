import SwiftUI
private func adaptive(_ dark:NSColor,_ light:NSColor)->Color {
    Color(nsColor:NSColor(name:nil){appearance in
        appearance.bestMatch(from:[.darkAqua,.aqua]) == .darkAqua ? dark:light
    })
}
let panelSurface=adaptive(.black,.white)
let mint=adaptive(NSColor(srgbRed:0.10,green:0.88,blue:0.69,alpha:1),NSColor(srgbRed:0,green:0.46,blue:0.36,alpha:1))
let violet=adaptive(NSColor(srgbRed:0.62,green:0.51,blue:1,alpha:1),NSColor(srgbRed:0.39,green:0.25,blue:0.82,alpha:1))

struct ProviderIcon:View {
    let service:String
    let light:Bool

    var resource:String {
        service == "Antigravity" ? "Antigravity" : (light ? "CodexLight" : "CodexDark")
    }

    var icon:NSImage? {
        if let image=NSImage(named:resource) {return image}
        #if SMOKE || QUOTA_TESTS
        return NSImage(contentsOfFile:"ProviderIcons/"+resource+".png")
        #else
        return nil
        #endif
    }

    var body:some View {
        // macOS app icons include a transparent margin around the visible tile.
        if let icon {
            Image(nsImage:icon).renderingMode(.original).resizable().interpolation(.high)
                .frame(width:38,height:38).frame(width:32,height:32)
                .accessibilityHidden(true)
        }
    }
}

struct SeasonMark:View {
    let season:Season
    let size:CGFloat
    var body:some View{
        Image(systemName:season.symbol).font(.system(size:size,weight:.medium))
            .foregroundStyle(season.ink).accessibilityLabel(season.title+"季")
            .allowsHitTesting(false)
    }
}
extension Season {
    var ink:Color {
        let colors:[Color]=[.pink,.orange,Color(red:0.82,green:0.37,blue:0.1),.cyan]
        return colors[rawValue]
    }
}

// Draw only the decoration on each frame. Keep the dashboard and quota model off the clock.
private struct SeasonalMotion:View {
    let season:Season
    let intensity:MotionLevel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body:some View{
        if !reduceMotion {
            TimelineView(.animation(minimumInterval:1.0/20.0)){clock in
                Canvas{ctx,size in
                    let phase=clock.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy:16)/16
                    let angle=phase*2*Double.pi
                    let ink=season.ink
                    let count=intensity.count
                    for i in 0..<count {
                        let u=Double(i)
                        let v=(phase+(u+0.6)/Double(count)).truncatingRemainder(dividingBy:1)
                        let y=(season == .summer ? 1-v:v)*(size.height+12)-6
                        let inset=6.5+2*sin(angle*2+u*7)
                        let middle=i%4==2
                        let x=middle ? size.width*0.49+18*sin(u*4.71+angle):(i%2==0 ? inset:size.width-inset)
                        var g=ctx
                        g.opacity=(middle ? 0.18:0.60)*(0.75+0.25*cos(2*angle+u))
                        g.translateBy(x:x,y:y)
                        g.rotate(by:.radians(0.7*sin(angle*3+u)+u))
                        switch season {
                        case .spring:
                            g.fill(Path(ellipseIn:CGRect(x:-1.15,y:-2.8,width:2.3,height:5.6)),with:.color(ink))
                        case .summer:
                            let r=1.5+0.6*sin(angle*3+u)
                            g.fill(Path(ellipseIn:CGRect(x:-r,y:-r,width:r*2,height:r*2)),with:.color(ink))
                        case .autumn:
                            var diamond=Path()
                            diamond.addLines([CGPoint(x:0,y:-3),CGPoint(x:1.7,y:0),CGPoint(x:0,y:3),CGPoint(x:-1.7,y:0)])
                            diamond.closeSubpath()
                            g.fill(diamond,with:.color(ink))
                        case .winter:
                            if i%3==1 {
                                for _ in 0..<3 {
                                    var l=Path()
                                    l.move(to:CGPoint(x:0,y:-3));l.addLine(to:CGPoint(x:0,y:3))
                                    g.stroke(l,with:.color(ink),lineWidth:0.9)
                                    g.rotate(by:.degrees(60))
                                }
                            }else{
                                g.fill(Path(ellipseIn:CGRect(x:-1.4,y:-1.4,width:2.8,height:2.8)),with:.color(ink))
                            }
                        }
                    }
                }
            }.allowsHitTesting(false).accessibilityHidden(true)
        }
    }
}

extension View {
    func oledCard(_ radius:CGFloat=16)->some View {
        let shape=RoundedRectangle(cornerRadius:radius,style:.continuous)
        return background(panelSurface,in:shape)
            .overlay(shape.strokeBorder(.primary.opacity(0.18),lineWidth:0.7).allowsHitTesting(false))
    }
}

private struct AccountFrames:PreferenceKey {
    static var defaultValue:[String:CGRect]{[:]}
    static func reduce(value:inout [String:CGRect],nextValue:()->[String:CGRect]){
        value.merge(nextValue(),uniquingKeysWith:{_,new in new})
    }
}

private struct OrderViewport:EnvironmentKey {
    static let defaultValue:(ScrollViewProxy,CGFloat)?=nil
}
private extension EnvironmentValues {
    var orderViewport:(ScrollViewProxy,CGFloat)? {
        get { self[OrderViewport.self] }
        set { self[OrderViewport.self]=newValue }
    }
}
private struct OrderScroll<Content:View>:View {
    @ViewBuilder var content:()->Content
    var body:some View {
        GeometryReader{g in
            ScrollViewReader{proxy in
                ScrollView{content().environment(\.orderViewport,(proxy,g.size.height))}
                    .coordinateSpace(name:"accountViewport")
            }
        }
    }
}

// Local gestures keep the account and its metadata out of the system pasteboard.
struct AccountStack<Row:View>:View {
    @ObservedObject var model:Monitor
    let accounts:[Account]
    var cards=true
    @ViewBuilder var row:(Account)->Row
    @Environment(\.orderViewport) private var viewport
    private let space="accountViewport"
    @State private var frames=[String:CGRect]()
    @GestureState private var drag:Drag?
    private struct Drag {let id:String;let location:CGPoint}
    private var ids:[String]{accounts.map(\.id)}
    private func insertion(_ point:CGPoint)->Int? {
        if let (_,height)=viewport,!(0...height).contains(point.y){return nil}
        guard let first=ids.first.flatMap({frames[$0]}),let last=ids.last.flatMap({frames[$0]}),
              point.x >= first.minX-10,point.x <= first.maxX+10,
              point.y >= first.minY-10,point.y <= last.maxY+10,
              ids.allSatisfy({frames[$0] != nil}) else{return nil}
        return ids.firstIndex{point.y < (frames[$0]?.midY ?? 0)} ?? ids.count
    }
    private var scrollTarget:String? {
        guard let (_,height)=viewport,let point=drag?.location,insertion(point) != nil else{return nil}
        if point.y<28 {return ids.last{(frames[$0]?.minY ?? 0) < -1}}
        if point.y>height-28 {return ids.first{(frames[$0]?.maxY ?? 0)>height+1}}
        return nil
    }
    private func move(_ id:String,_ slot:Int){
        withAnimation(.easeInOut(duration:0.18)){model.moveAccount(id,in:ids,to:slot)}
    }
    private func grip(_ a:Account)->some View {
        let active=drag?.id==a.id
        return HStack(spacing:2){
            ForEach(0..<2,id:\.self){_ in
                VStack(spacing:2){ForEach(0..<3,id:\.self){_ in Circle().frame(width:2.5,height:2.5)}}
            }
        }.foregroundStyle(active ? mint:.primary.opacity(0.48))
        .frame(width:cards ? 16:14,height:32)
        .frame(width:cards ? 50:68,height:cards ? 46:54,alignment:.leading)
        .contentShape(Rectangle())
        .help("按住并上下拖动，调整账号和悬浮球顺序")
        .accessibilityElement(children:.ignore)
        .accessibilityLabel("调整"+model.tag(a)+"的顺序")
        .accessibilityAction(named:"上移"){if let i=ids.firstIndex(of:a.id),i>0{move(a.id,i-1)}}
        .accessibilityAction(named:"下移"){if let i=ids.firstIndex(of:a.id),i+1<ids.count{move(a.id,i+2)}}
        .gesture(DragGesture(minimumDistance:3,coordinateSpace:.named(space))
            .updating($drag){value,state,_ in state=Drag(id:a.id,location:value.location)}
            .onEnded{value in
                if let slot=insertion(value.location){move(a.id,slot)}
            })
    }
    var body:some View {
        let slot=drag.flatMap{insertion($0.location)}
        VStack(spacing:10){
            ForEach(accounts){a in
                row(a)
                    .background(GeometryReader{g in
                        Color.clear.preference(key:AccountFrames.self,value:[a.id:g.frame(in:.named(space))])
                    })
                    .opacity(drag?.id==a.id ? 0.58:1)
                    .overlay(alignment:.topLeading){
                        if accounts.count>1 {grip(a).padding(.top,cards ? 7:1)}
                    }
            }
        }
        .task(id:scrollTarget){
            guard let target=scrollTarget,let (proxy,_)=viewport,let point=drag?.location else{return}
            do {try await Task.sleep(nanoseconds:330_000_000)} catch {return}
            withAnimation(.easeInOut(duration:0.18)){
                proxy.scrollTo(target,anchor:point.y<28 ? .top:.bottom)
            }
        }
        .onPreferenceChange(AccountFrames.self){frames=$0}
        .overlay(alignment:.topLeading){
            if let slot,let drag,let item=accounts.first(where:{$0.id==drag.id}){
                let origin=frames[ids[0]]?.minY ?? 0
                let y=slot==accounts.count ? (frames[ids[slot-1]]?.maxY ?? 0)+4:(frames[ids[slot]]?.minY ?? 0)-5
                ZStack(alignment:.topLeading){
                    Capsule().fill(mint).frame(height:2).offset(y:max(1,y-origin))
                Label(model.tag(item),systemImage:"arrow.up.arrow.down")
                    .font(.caption.bold()).lineLimit(1).padding(.horizontal,10).padding(.vertical,6)
                    .foregroundStyle(panelSurface).background(mint,in:Capsule()).shadow(radius:4)
                    .offset(x:18,y:drag.location.y-origin-12)
                }.allowsHitTesting(false)
            }
        }.animation(.easeOut(duration:0.12),value:slot)
    }
}

struct Card:View {
    @ObservedObject var model:Monitor
    let a:Account
    let compact:Bool
    @State var editing=false
    var color:Color {a.live ? model.ink(a):.secondary}
    var body:some View {
        VStack(alignment:.leading,spacing:compact ? model.sizing.menu.gap:model.sizing.floating.gap){
            HStack(spacing:7){
                ProviderIcon(service:a.service,light:model.lightTheme).padding(.leading,5)
                VStack(alignment:.leading,spacing:2){
                    HStack(spacing:6){
                        if model.tag(a) != a.service {
                            Text(model.tag(a)).font(.caption.bold()).foregroundStyle(color).lineLimit(1).frame(maxWidth:80,alignment:.leading).fixedSize(horizontal:true,vertical:false).help(model.tag(a))
                        }
                        Text(a.service).font(.system(size:13,weight:.bold))
                        if !a.plan.isEmpty {Text(a.plan).font(.caption.bold()).foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.75)}
                        if !a.workspace.isEmpty && model.rows.filter({$0.name==a.name && $0.service==a.service}).count>1 {Text("· "+String(a.workspace.suffix(5))).font(.caption)}
                    }
                    Text(a.name).font(.system(size:11)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle).help(a.name)
                }
                Spacer(minLength:0)
                if a.live {Circle().fill(mint).frame(width:6,height:6).help("上次成功 "+timeText(a.stamp,"HH:mm:ss"))}
                Button{editing.toggle()} label:{Image(systemName:editing ? "checkmark.circle.fill":"slider.horizontal.3").foregroundStyle(editing ? color:.secondary)}.buttonStyle(.plain).help("订阅显示设置")
                Menu {
                    Button("悬浮球名称与显示设置"){editing.toggle()}
                    Text(a.originLabel)
                    Button("检查登录状态"){model.checkIdentity(a)}
                        .disabled(model.busy || model.login || model.offline || a.waitingForLimit)
                    Button("重新登录"){model.signIn(a.source,google:a.service=="Antigravity")}
                        .disabled(model.busy || model.login || model.offline || a.waitingForLimit)
                    Button("隐藏此账号"){model.hide(a)}
                    if model.connections.contains(a.source){Button("移除连接"){model.remove(a.source)}}
                } label:{Image(systemName:"ellipsis").frame(width:18,height:18)}
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            }
            AccountHealth(model:model,a:a)
            if editing {Customize(model:model,a:a)}
            ForEach(a.choices.filter{!model.subscription(a).hidden.contains($0)},id:\.self){label in
                if let q=a.limits.first(where:{$0.label==label}) {
                let expired = !q.current(at:Date())
                let ink:Color = !a.live || expired ? .secondary : model.ink(a,label)
                VStack(spacing:5){
                    HStack(spacing:4){
                        Text(q.label+(q.inferred==true ? " (推算)":"")).font(.system(size:11.5,weight:.medium)).lineLimit(1).minimumScaleFactor(0.8)
                        Spacer(minLength:1)
                        if expired {Text("已过期").font(.caption).foregroundStyle(.orange)}
                        else if let t=q.reset,a.live {
                            Text(timeText(t,Calendar.current.isDateInToday(t) ? "HH:mm":"M/d HH:mm")+" 重置").foregroundStyle(.secondary).font(.system(size:10)).monospacedDigit().fixedSize()
                        }
                        Text(q.value).font(.system(size:13,weight:.bold,design:.rounded)).monospacedDigit().fixedSize().frame(minWidth:39,alignment:.trailing).foregroundStyle(ink)
                    }
                    GeometryReader{g in
                        Capsule().fill(ink.opacity(0.13)).overlay(alignment:.leading){
                            Capsule().fill(ink).frame(width:g.size.width*q.percent/100)
                        }
                    }.frame(height:compact ? 4:6)
                }.help(q.origin ?? a.originLabel)
                } else {
                    HStack{Text(label);Spacer();Text((a.attempts?.count ?? 0)>1 ? "补查后仍缺失":"未返回").help("没有取得独立的周期数据。已查询 " + (a.attempts ?? []).joined(separator:"、"))}.font(.caption).foregroundStyle(.secondary)
                }
            }
            if a.live,let attempts=a.attempts,attempts.count>1 {
                HStack(alignment:.top,spacing:5){
                    Image(systemName:"arrow.triangle.branch")
                    Text(attempts.joined(separator:" → ")).fixedSize(horizontal:false,vertical:true)
                }.font(.system(size:10.5)).foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal,compact ? 12:15)
        .padding(.vertical,compact ? 14:15)
        .oledCard()
    }
}
private struct Heights:PreferenceKey {
    static var defaultValue:[String:CGFloat] { [:] }
    static func reduce(value:inout [String:CGFloat],nextValue:()->[String:CGFloat]){
        value.merge(nextValue(),uniquingKeysWith:{_,new in new})
    }
}
private extension View {
    func measure(_ key:String)->some View {
        background(GeometryReader{g in Color.clear.preference(key:Heights.self,value:[key:g.size.height])})
    }
}
struct Dashboard:View {
    @ObservedObject var model:Monitor
    let compact:Bool
    let resize:(CGFloat)->Void
    let toggle:()->Void
    @State var filter="全部"
    @State var manage=false
    @State var stats=false
    @State var global=false
    var list:[Account]{model.visible.filter{filter=="全部" || filter==$0.service}}
    var body:some View {
        VStack(spacing:0){
            HStack(spacing:8){
                Image(systemName:"gauge.with.dots.needle.67percent").font(.system(size:23,weight:.medium)).foregroundStyle(mint)
                VStack(alignment:.leading,spacing:2){
                    Text("QuotaLens").font(.system(size:18,weight:.bold,design:.rounded)).lineLimit(1).minimumScaleFactor(0.82)
                    Text(model.rows.isEmpty ? "尚未添加账号":"剩余额度 · \(model.visible.filter{$0.live}.count)/\(model.visible.count) 在线").lineLimit(1).minimumScaleFactor(0.8).font(.system(size:10.5)).foregroundStyle(.secondary)
                }
                Spacer(minLength:1)
                if model.seasonal {
                    SeasonMark(season:model.season,size:14)
                    Spacer(minLength:1)
                }
                Button{global=false;stats.toggle();manage=false} label:{Image(systemName:stats ? "list.bullet":"chart.bar.fill").foregroundStyle(stats ? mint:.primary)}.disabled(model.rows.isEmpty).help(stats ? "返回额度":"用量统计")
                Button{model.refresh()} label:{Image(systemName:"arrow.clockwise")}.disabled(model.busy || model.login || model.offline || model.rows.isEmpty).help("立即刷新（限流期间暂停）")
                Button{global=false;stats=false;manage.toggle()} label:{Image(systemName:manage ? "checkmark.circle.fill":"person.crop.circle.badge.plus")}.help("管理账号")
                Button{global.toggle();manage=false;stats=false} label:{Image(systemName:global ? "checkmark.circle.fill":"gearshape").foregroundStyle(global ? mint:.primary)}.help(global ? "返回额度":"全局设置")
                if !compact {Button(action:toggle){Image(systemName:"chevron.down")}.help("收起列表")}
            }.buttonStyle(.plain).font(.system(size:15,weight:.medium)).padding(.horizontal,13).padding(.vertical,17).measure("header")
            if global {
                OrderScroll{GlobalSettings(model:model,compact:compact){global=false}.measure("body")}
            }else if stats {
                ScrollView{Statistics(model:model).measure("body")}
            }else if manage {
                ScrollView{Connect(model:model){manage=false}.measure("body")}
            } else {
                HStack(spacing:3){
                    ForEach(["全部","Codex","Antigravity"],id:\.self){label in
                        Button{filter=label} label:{
                            Text(label).font(.system(size:12,weight:.semibold))
                                .foregroundStyle(filter==label ? mint:Color.primary.opacity(0.8))
                                .frame(maxWidth:.infinity,minHeight:24)
                                .background(filter==label ? mint.opacity(0.15):.clear,in:RoundedRectangle(cornerRadius:7))
                                .contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityAddTraits(filter==label ? .isSelected:[])
                    }
                }.padding(3).oledCard(10).padding(.horizontal,14).padding(.bottom,11).measure("picker")
                OrderScroll{
                    VStack(spacing:10){
                        if list.isEmpty {
                            VStack(spacing:12){
                                Image(systemName:"person.2").font(.largeTitle)
                                Text(model.busy ? "正在查询额度…":"暂无可见账号")
                                Button("管理账号"){stats=false;manage=true}
                            }.foregroundStyle(.secondary).padding(.top,50)
                        }
                        AccountStack(model:model,accounts:list){a in Card(model:model,a:a,compact:compact)}
                    }.padding(.horizontal,13).frame(maxWidth:.infinity).padding(.bottom,12).measure("body")
                }
            }
            Divider()
            HStack(spacing:5) {
                Text(model.offline ? "网络离线" : model.busy ? "正在更新…" : model.rows.isEmpty ? "未启用监控":"上次检查 "+timeText(model.updated,"HH:mm:ss")).monospacedDigit()
                Spacer()
                Menu{
                    Toggle("仅手动刷新",isOn:$model.manualOnly)
                    Divider()
                    Button("全局设置"){manage=false;stats=false;global=true}
                    Button("管理账号"){global=false;stats=false;manage=true}
                    Button("卸载并清除数据…"){model.openUninstaller()}
                    Divider()
                    Button("退出 QuotaLens"){NSApp.terminate(nil)}
                }label:{Text(model.manualOnly ? "仅手动":"智能刷新").fixedSize()}.menuStyle(.borderlessButton).fixedSize()
                Divider().frame(height:14).padding(.horizontal,2)
                Button { NSApp.terminate(nil) } label: {
                    HStack(spacing:4){Image(systemName:"power");Text("退出")}
                        .fixedSize().frame(minHeight:26).contentShape(Rectangle())
                }.buttonStyle(.plain).help("退出 QuotaLens").accessibilityLabel("退出 QuotaLens")
            }.font(.system(size:11)).foregroundStyle(.secondary).padding(.horizontal,13).frame(height:39).measure("footer")
        }.background(panelSurface)
        .overlay {
            if model.seasonal && model.seasonalMotion && model.panelVisible && !global && !stats && !manage {
                SeasonalMotion(season:model.season,intensity:model.motionLevel)
            }
        }
        .onPreferenceChange(Heights.self){parts in
            guard parts["body"] != nil, parts["header"] != nil, parts["footer"] != nil else{return}
            resize(ceil(parts.values.reduce(0,+))+3)
        }
    }
}

