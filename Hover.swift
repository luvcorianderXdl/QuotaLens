import SwiftUI

func quotaCountdown(_ reset:Date?,at now:Date)->String {
    guard let reset else{return "重置时间未知"}
    let seconds=reset.timeIntervalSince(now)
    guard seconds>0 else{return "等待刷新"}
    if seconds<60{return "\(Int(ceil(seconds)))秒后重置"}
    let minutes=Int(ceil(seconds/60))
    if minutes%1440==0{return "\(minutes/1440)天后重置"}
    if minutes>=1440{
        let hours=minutes%1440/60,rest=minutes%60
        return "\(minutes/1440)天"+(hours>0 ? " \(hours)小时":"")+(rest>0 ? " \(rest)分":"")+"后重置"
    }
    if minutes%60==0{return "\(minutes/60)小时后重置"}
    if minutes>=60{return "\(minutes/60)小时 \(minutes%60)分后重置"}
    return "\(minutes)分钟后重置"
}

struct HoverCard:View {
    @ObservedObject var model:Monitor
    let id:String
    var body:some View {
        if let a=model.visible.first(where:{$0.id==id}) {
            TimelineView(.periodic(from:.now,by:1)){clock in
                VStack(alignment:.leading,spacing:11){
                    HStack(spacing:6){
                        Text(model.tag(a)).foregroundStyle(model.ink(a)).lineLimit(1).truncationMode(.middle)
                        if model.tag(a) != a.service{Text(a.service).fixedSize()}
                        Spacer(minLength:0)
                        Text(a.plan).foregroundStyle(.secondary).lineLimit(1)
                    }.font(.system(size:13,weight:.semibold))
                    Text(a.name).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                    Divider()
                    ForEach(a.choices,id:\.self){label in
                        let q=a.limits.first{$0.label==label}
                        let ink:Color=a.live && q?.current(at:clock.date)==true ? model.ink(a,label):.secondary
                        VStack(alignment:.leading,spacing:4){
                            HStack{
                                if model.displayedLabel(a)==label{
                                    Image(systemName:"circle.inset.filled").font(.system(size:9)).foregroundStyle(ink)
                                }
                                Text(label).font(.system(size:12,weight:.medium))
                                Spacer()
                                Text((q?.inferred==true ? "≈":"")+(q?.value ?? "—"))
                                    .font(.system(size:14,weight:.bold,design:.rounded)).foregroundStyle(ink)
                            }
                            if let q {
                                GeometryReader { geo in
                                    Capsule().fill(ink.opacity(0.14)).overlay(alignment:.leading){
                                        Capsule().fill(ink).frame(width:geo.size.width*min(1,max(0,q.percent/100)))
                                    }
                                }.frame(height:4)
                                if a.live {Text(quotaCountdown(q.reset,at:clock.date)).foregroundStyle(.secondary).font(.caption)}
                            }
                        }
                    }
                    HStack{
                        Circle().fill(a.live ? mint:Color.orange).frame(width:6,height:6)
                        Text(a.live ? "最近更新":"历史记录 · 未实时更新")
                        Spacer()
                        Text(timeText(a.stamp,"M/d HH:mm:ss")).monospacedDigit()
                    }.font(.caption).foregroundStyle(.secondary)
                }.padding(14).frame(width:262).oledCard(16)
            }
        }
    }
}

enum OrbLayout {
    static func index(fromTop y:CGFloat,count:Int,scale:CGFloat)->Int?{
        let i=Int(((y/scale-DockSizing.cap)/DockSizing.step).rounded())
        guard i>=0,i<count,abs(y/scale-DockSizing.cap-CGFloat(i)*DockSizing.step)<=32 else{return nil}
        return i
    }
    static func tab(_ expanded:CGRect,left:Bool)->CGRect {
        CGRect(x:left ? expanded.minX:expanded.maxX-10,y:round(expanded.midY-31),width:10,height:62)
    }
    static func preview(in screen:CGRect,orb:CGRect,y:CGFloat,size:CGSize)->CGRect{
        let f=screen.insetBy(dx:8,dy:8)
        let width=min(f.width,size.width),height=min(f.height,size.height)
        let x=orb.midX<f.midX ? orb.maxX+9:orb.minX-9-width
        return CGRect(x:Layout.clamp(x,f.minX,f.maxX-width),y:Layout.clamp(round(y-height/2),f.minY,f.maxY-height),width:width,height:height)
    }
}

enum FullScreenCheck {
    // Window metadata only. Compare in Quartz coordinates on the orb's own display.
    static func fills(_ rect:CGRect,display:CGRect)->Bool {
        abs(rect.minX-display.minX)<2 && abs(rect.minY-display.minY)<2 &&
        abs(rect.width-display.width)<3 && abs(rect.height-display.height)<3
    }
    static func active(_ displayID:CGDirectDisplayID)->Bool{
        let bounds=CGDisplayBounds(displayID)
        guard !bounds.isEmpty,let entries=CGWindowListCopyWindowInfo([.optionOnScreenOnly,.excludeDesktopElements],kCGNullWindowID) as? [JSON] else{return false}
        for entry in entries {
            guard entry[kCGWindowLayer as String] as? Int==0,
                  entry[kCGWindowOwnerPID as String] as? Int32 != ProcessInfo.processInfo.processIdentifier,
                  (entry[kCGWindowAlpha as String] as? Double ?? 1)>0,
                  let raw=entry[kCGWindowBounds as String] as? [String:CGFloat],
                  let rect=CGRect(dictionaryRepresentation:raw as CFDictionary) else{continue}
            if fills(rect,display:bounds){return true}
        }
        return false
    }
}

extension App {
    func setupHover(_ handle:Handle){
        preview.isOpaque=false
        preview.backgroundColor = .clear
        preview.ignoresMouseEvents=true
        preview.isReleasedWhenClosed=false
        preview.level = .floating
        preview.hasShadow=true
        preview.hidesOnDeactivate=false
        preview.collectionBehavior=[.canJoinAllSpaces,.fullScreenAuxiliary]
        ball.acceptsMouseMovedEvents=true
        handle.pointChanged={ [weak self] point in self?.pointerChanged(point) }
        handle.pressed={ [weak self] in self?.cancelHover();self?.reveal() }
        NotificationCenter.default.addObserver(self,selector:#selector(displayChanged),name:NSApplication.didChangeScreenParametersNotification,object:nil)
    }
    @objc func displayChanged(){cancelHover();restore()}
    func reveal(){
        tuckTask?.cancel()
        if model.dimmed {model.dimmed=false}
    }
    func clearWheel(){
        wheelTask?.cancel()
        wheelTask=nil
        if model.temporaryQuota != nil {model.temporaryQuota=nil}
    }
    func wheel(_ delta:Int,paging:Bool){
        guard !model.tucked,ball.isVisible,!model.stopping,!model.orbDetached else{return}
        let point=pointerPosition()
        reveal()
        if !paging,model.scrollPreview,let (id,_)=ringAt(point),
           let a=model.visible.first(where:{$0.id==id}),a.live {
            let labels=a.choices.filter{label in a.limits.contains{$0.label==label && $0.current(at:Date()) && (0...100).contains($0.percent)}}
            if labels.count>1 {
                pointerChanged(point)
                let i=labels.firstIndex(of:model.displayedLabel(a)) ?? (delta>0 ? -1:0)
                model.temporaryQuota=(id,labels[(i+delta+labels.count)%labels.count])
                wheelTask?.cancel()
                wheelTask=Task { @MainActor [weak self] in
                    do{try await Task.sleep(for:.seconds(3))}catch{return}
                    self?.model.temporaryQuota=nil
                }
                return
            }
        }
        model.page=max(0,min(model.rings.count-model.capacity,model.page+delta))
        cancelHover()
        pointerChanged(point)
    }
    func cancelHover(){
        clearWheel()
        previewTask?.cancel()
        previewTask=nil
        hoverID=nil
        preview.orderOut(nil)
        preview.contentView=nil
    }
    func ringAt(_ point:CGPoint)->(String,CGFloat)?{
        let all=model.rings
        let start=min(model.page,max(0,all.count-model.capacity))
        let count=min(all.count,model.capacity)
        let x=point.x-ball.frame.midX
        guard abs(x)<=32*model.scale,let i=OrbLayout.index(fromTop:ball.frame.maxY-point.y,count:count,scale:model.scale) else{return nil}
        let center=ball.frame.maxY-(DockSizing.cap+CGFloat(i)*DockSizing.step)*model.scale
        guard hypot(x,point.y-center)<=32*model.scale else{return nil}
        return (all[start+i].account.id,center)
    }
    func pointerChanged(_ point:CGPoint?){
        guard !model.stopping,ball.isVisible,(ball.contentView as? Handle)?.dragging != true else{return}
        guard let point,ball.frame.contains(point) else{
            cancelHover();queueTuck();return
        }
        reveal()
        if model.tucked {
            model.tucked=false
            ball.setFrame(expandedFrame,display:true)
            return
        }
        guard let (id,_)=ringAt(point) else{cancelHover();return}
        if let item=model.temporaryQuota,item.account != id {clearWheel()}
        guard model.hoverEnabled,!panel.isVisible else{
            if hoverID != nil {cancelHover()}
            return
        }
        if id==hoverID{return}
        cancelHover()
        hoverID=id
        previewTask=Task{ @MainActor [weak self] in
            do{try await Task.sleep(nanoseconds:400_000_000)}catch{return}
            guard let self,self.hoverID==id,self.ball.isVisible,!self.panel.isVisible,
                  let (current,y)=self.ringAt(self.pointerPosition()),current==id else{self?.cancelHover();return}
            self.openPreview(id,y:y)
        }
    }
    func openPreview(_ id:String,y:CGFloat){
        guard let display=ball.screen else{return}
        preview.appearance=ball.appearance
        let host=NSHostingView(rootView:HoverCard(model:model,id:id).fixedSize())
        let size=host.fittingSize
        host.sizingOptions=[]
        preview.contentView=host
        preview.setFrame(OrbLayout.preview(in:display.visibleFrame,orb:ball.frame,y:y,size:size),display:true)
        preview.orderFrontRegardless()
    }
    func queueTuck(){
        tuckTask?.cancel()
        guard (model.autoTuck || model.idleFade),!model.tucked,!panel.isVisible,ball.isVisible,!model.stopping else{return}
        let tuck=model.autoTuck
        tuckTask=Task{ @MainActor [weak self] in
            do{try await Task.sleep(nanoseconds:tuck ? 850_000_000:2_500_000_000)}catch{return}
            guard let self,!self.model.stopping,!self.panel.isVisible,self.ball.isVisible,
                  !self.ball.frame.contains(self.pointerPosition()),!self.model.orbDetached,
                  (self.ball.contentView as? Handle)?.dragging != true else{return}
            self.cancelHover()
            if !tuck {
                if self.model.idleFade {self.model.dimmed=true}
                return
            }
            guard self.model.autoTuck else{return}
            self.model.tucked=true
            self.ball.setFrame(OrbLayout.tab(self.expandedFrame,left:self.model.left),display:true)
        }
    }
    func updateScreenChecks(){
        let enabled=model.hideInFullScreen && model.orbEnabled && !model.rings.isEmpty && !model.stopping
        guard enabled else{
            screenCheck?.invalidate();screenCheck=nil
            return
        }
        if screenCheck==nil {
            let t=Timer.scheduledTimer(withTimeInterval:2,repeats:true){ [weak self] _ in
                Task{@MainActor in self?.checkScreen()}
            }
            t.tolerance=0.35
            screenCheck=t
        }
    }
    func checkScreen(){
        guard !model.stopping,model.hideInFullScreen,model.orbEnabled,!model.rings.isEmpty,
              model.suspended.isEmpty,(ball.contentView as? Handle)?.dragging != true,
              let display=orbDisplay else{return}
        let hidden=fullScreenDetector(CGDirectDisplayID(displayID(display)))
        if hidden==ball.isVisible {restore()}
    }
    var orbDisplay:NSScreen? {
        let id=prefs.integer(forKey:"orbScreen")
        return NSScreen.screens.first(where:{displayID($0)==id}) ?? ball.screen ?? NSScreen.screens.first(where:{$0.frame.contains(pointerPosition())}) ?? NSScreen.main
    }
}
