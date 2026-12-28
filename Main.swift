import SwiftUI

final class SidePanel:NSPanel {
    var didHide:()->Void={}
    override func orderOut(_ sender:Any?){
        super.orderOut(sender)
        didHide()
    }
    override var canBecomeKey:Bool{true}
    override func cancelOperation(_ sender:Any?){orderOut(nil)}
}
final class Handle:NSHostingView<Orb> {
    var pointChanged:(CGPoint?)->Void={_ in}
    var pressed:()->Void={}
    private var area:NSTrackingArea?
    override func updateTrackingAreas(){
        super.updateTrackingAreas()
        if let area {removeTrackingArea(area)}
        let region=NSTrackingArea(rect:.zero,options:[.activeAlways,.inVisibleRect,.mouseEnteredAndExited,.mouseMoved,.enabledDuringMouseDrag],owner:self,userInfo:nil)
        addTrackingArea(region)
        area=region
    }
    override func mouseEntered(with event:NSEvent){pointChanged(NSEvent.mouseLocation)}
    override func mouseMoved(with event:NSEvent){pointChanged(NSEvent.mouseLocation)}
    override func mouseExited(with event:NSEvent){pointChanged(nil)}
    var action:(NSPoint?)->Void={_ in}
    var scroll:(Int,Bool)->Void={_,_ in}
    private var accumulated:CGFloat=0
    private var lastStep:TimeInterval=0
    override func scrollWheel(with event:NSEvent){
        guard !dragging,event.momentumPhase.isEmpty,event.scrollingDeltaY != 0 else{return}
        let delta=event.scrollingDeltaY
        if event.hasPreciseScrollingDeltas {
            if event.phase.contains(.began) || delta*accumulated<0 {accumulated=0}
            accumulated+=delta
            guard abs(accumulated)>=12,event.timestamp-lastStep>0.20 else{return}
            lastStep=event.timestamp
            accumulated=0
        }
        scroll(delta<0 ? 1:-1,event.modifierFlags.contains(.option))
    }
    var start=NSPoint.zero
    var origin=NSPoint.zero
    var dragging=false
    override func hitTest(_ point:NSPoint)->NSView?{rootView.model.tucked || rootView.model.dockShape.path(in:bounds).contains(point) ? self:nil}
    override func acceptsFirstMouse(for event:NSEvent?)->Bool{true}
    override func mouseDown(with event:NSEvent){
        beginDrag(at:NSEvent.mouseLocation)
    }
    func beginDrag(at point:NSPoint){
        pressed()
        start=point
        origin=window?.frame.origin ?? .zero
        dragging=false
    }
    override func mouseDragged(with event:NSEvent){
        drag(to:NSEvent.mouseLocation)
    }
    func drag(to p:NSPoint){
        let dx=p.x-start.x,dy=p.y-start.y
        guard dragging || hypot(dx,dy)>4 else{return}
        dragging=true
        window?.setFrameOrigin(NSPoint(x:origin.x+dx,y:origin.y+dy))
        if let frame=window?.frame,abs(frame.minX-origin.x)>1 {setDetached(true)}
    }
    private func setDetached(_ detached:Bool){
        let model=rootView.model
        guard model.orbDetached != detached else{return}
        let reduce=NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        withAnimation(reduce ? nil:.easeInOut(duration:0.15)){
            model.orbDetached=detached
        }
        DispatchQueue.main.asyncAfter(deadline:.now()+0.17){[weak self] in self?.window?.invalidateShadow()}
    }
    override func mouseUp(with event:NSEvent){endDrag(at:NSEvent.mouseLocation)}
    func endDrag(at point:NSPoint){
        let moved=dragging
        dragging=false
        action(moved ? point:nil)
        setDetached(false)
    }
}

struct Layout {
    static func clamp(_ n:CGFloat,_ low:CGFloat,_ high:CGFloat)->CGFloat{max(low,min(n,high))}
    static func list(in area:NSRect,menuX:CGFloat?,ball:NSRect,height:CGFloat,sizing:BubbleSizing=BubbleSizing())->NSRect {
        let f=area.insetBy(dx:8,dy:8)
        let w=min(menuX == nil ? sizing.floating.width:sizing.menu.width,f.width),h=min(ceil(height),f.height)
        let x=menuX.map{$0-w/2} ?? (ball.midX<f.midX ? ball.maxX+8:ball.minX-8-w)
        let y=menuX == nil ? ball.midY-h/2 : f.maxY-h
        return NSRect(x:clamp(round(x),f.minX,f.maxX-w),y:clamp(round(y),f.minY,f.maxY-h),width:w,height:h)
    }
    static func orb(in f:NSRect,left:Bool,fraction:CGFloat,count:Int=1,scale:CGFloat=1)->NSRect {
        let size=DockSizing.size(count:count,scale:scale),h=size.height,w=size.width
        return NSRect(x:left ? f.minX:f.maxX-w,y:round(f.minY+8+clamp(fraction,0,1)*max(0,f.height-16-h)),width:w,height:h)
    }
}

@main @MainActor final class App:NSObject,NSApplicationDelegate {
    static func main(){
        if CommandLine.arguments.dropFirst().first=="--unregister-login-item" {
            do{try Startup.unregister();return}catch{exit(1)}
        }
        let app=NSApplication.shared
        let owner=App()
        app.delegate=owner
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(owner){app.run()}
    }
    let model=Monitor()
    let changes=SystemChanges()
    let notifications=NotificationBridge()
    let panel=SidePanel(contentRect:NSRect(x:0,y:0,width:364,height:400),styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
    let ball=NSPanel(contentRect:NSRect(x:0,y:0,width:50,height:50),styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
    let preview=NSPanel(contentRect:.zero,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
    var hoverID:String?
    var previewTask:Task<Void,Never>?
    var tuckTask:Task<Void,Never>?
    var wheelTask:Task<Void,Never>?
    var expandedFrame=CGRect.zero
    var screenCheck:Timer?
    var pointerPosition:()->CGPoint={NSEvent.mouseLocation}
    var fullScreenDetector:(CGDirectDisplayID)->Bool=FullScreenCheck.active
    let item=NSStatusBar.system.statusItem(withLength:NSStatusItem.squareLength)
    var anchor:NSPoint?
    var height:CGFloat=390
    var generation=0
    var monitor:Any?
    var localMonitor:Any?
    var screen:NSScreen? {
        let point=anchor ?? NSPoint(x:ball.frame.midX,y:ball.frame.midY)
        return NSScreen.screens.first{$0.frame.contains(point)} ?? NSScreen.main
    }
    func applicationDidFinishLaunching(_ notification:Notification){
        if let b=item.button {
            let symbol=NSImage(systemSymbolName:"gauge.with.dots.needle.67percent",accessibilityDescription:"QuotaLens")
            let image=symbol?.withSymbolConfiguration(.init(pointSize:16,weight:.regular))
            image?.isTemplate=true
            b.image=image
            b.imagePosition = .imageOnly
            b.title=""
            b.target=self;b.action=#selector(show)
            b.sendAction(on:[.leftMouseUp,.rightMouseUp])
            b.toolTip="QuotaLens · 左键查看所有账号，右键显示悬浮球开关和退出选项"
        }
        for p in [panel,ball] {
            p.appearance=NSAppearance(named:model.lightTheme ? .aqua:.darkAqua)
            p.level = .floating
            p.hidesOnDeactivate=false
            p.collectionBehavior=[.canJoinAllSpaces,.fullScreenAuxiliary]
            p.isOpaque=false
            p.backgroundColor = .clear
            p.hasShadow=true
            p.isMovable=false
            p.isReleasedWhenClosed=false
        }
        let handle=Handle(rootView:Orb(model:model))
        handle.sizingOptions=[]
        setupHover(handle)
        handle.scroll={ [weak self] delta,paging in self?.wheel(delta,paging:paging) }
        model.status={ [weak self] in self?.syncStack() }
        handle.action={ [weak self] p in self?.handle(p) }
        ball.contentView=handle
        if model.orbEnabled{restore()}
        let clicks:NSEvent.EventTypeMask=[.leftMouseDown,.rightMouseDown,.otherMouseDown]
        monitor=NSEvent.addGlobalMonitorForEvents(matching:clicks){[weak self] _ in
            self?.dismissOutside()
        }
        localMonitor=NSEvent.addLocalMonitorForEvents(matching:clicks){[weak self] event in
            self?.localClick(event)
            return event
        }
        NotificationCenter.default.addObserver(self,selector:#selector(lostKey),name:NSWindow.didResignKeyNotification,object:panel)
        panel.didHide={ [weak self] in self?.model.panelVisible=false;self?.queueTuck() }
        let nc=NotificationCenter.default
        for name in [NSNotification.Name.NSCalendarDayChanged,NSNotification.Name.NSSystemTimeZoneDidChange,NSNotification.Name.NSSystemClockDidChange] {
            nc.addObserver(self,selector:#selector(calendarChanged),name:name,object:nil)
        }
        nc.addObserver(self,selector:#selector(occlusionChanged),name:NSWindow.didChangeOcclusionStateNotification,object:panel)
        let workspace=NSWorkspace.shared.notificationCenter
        workspace.addObserver(self,selector:#selector(calendarChanged),name:NSWorkspace.didWakeNotification,object:nil)
        workspace.addObserver(self,selector:#selector(activeAppChanged),name:NSWorkspace.didActivateApplicationNotification,object:nil)
        workspace.addObserver(self,selector:#selector(spaceChanged),name:NSWorkspace.activeSpaceDidChangeNotification,object:nil)
        for name in [NSWorkspace.willSleepNotification,NSWorkspace.didWakeNotification,
                     NSWorkspace.screensDidSleepNotification,NSWorkspace.screensDidWakeNotification,
                     NSWorkspace.sessionDidResignActiveNotification,NSWorkspace.sessionDidBecomeActiveNotification] {
            workspace.addObserver(self,selector:#selector(powerChanged(_:)),name:name,object:nil)
        }
        for name in ["com.apple.screenIsLocked","com.apple.screenIsUnlocked"] {
            DistributedNotificationCenter.default().addObserver(self,selector:#selector(powerChanged(_:)),name:Notification.Name(name),object:nil,suspensionBehavior:.deliverImmediately)
        }
        if (CGSessionCopyCurrentDictionary() as? [String:Any])?["CGSSessionScreenIsLocked"] as? Bool == true {model.pause("lock")}
        #if SMOKE
        smoke()
        #else
        model.signedIn={ [weak self] in
            guard let self=self,!self.panel.isVisible else{return}
            self.present(NSEvent.mouseLocation,setup:true)
        }
        changes.start(model)
        notifications.install(model)
        model.start()
        if model.alertsEnabled && !model.visible.isEmpty {model.checkPermission(true)}
        if model.welcome {present(NSEvent.mouseLocation,setup:true)}
        #endif
    }
    @objc func calendarChanged(){model.updateSeason()}
    @objc func occlusionChanged(){
        let visible=panel.isVisible && panel.occlusionState.contains(.visible)
        if model.panelVisible != visible {model.panelVisible=visible}
    }
    func dismissOutside(){
        guard panel.isVisible,NSApp.modalWindow==nil,panel.attachedSheet==nil else{return}
        panel.orderOut(nil)
    }
    func localClick(_ event:NSEvent){
        guard panel.isVisible,let w=event.window else{return}
        // The two launchers handle their own toggles on mouse-up.
        if w===ball || w===item.button?.window || w.parent===panel || w.sheetParent===panel {return}
        if w===panel {
            if !NSBezierPath(roundedRect:panel.contentView?.bounds ?? .zero,xRadius:19,yRadius:19).contains(event.locationInWindow){dismissOutside()}
        }else if w.level.rawValue < NSWindow.Level.popUpMenu.rawValue {dismissOutside()}
    }
    @objc func activeAppChanged(_ n:Notification){
        checkScreen()
        if let app=n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
           app.processIdentifier != ProcessInfo.processInfo.processIdentifier {dismissOutside()}
    }
    @objc func spaceChanged(){cancelHover();dismissOutside();checkScreen()}
    @objc func lostKey(){
        let current=generation
        DispatchQueue.main.async { [weak self] in
            guard let self,current==self.generation,!self.panel.isKeyWindow,
                  NSApp.keyWindow==nil,NSEvent.pressedMouseButtons==0 else{return}
            self.dismissOutside()
        }
    }
    @objc func powerChanged(_ n:Notification){
        switch n.name {
        case NSWorkspace.willSleepNotification:model.pause("sleep")
        case NSWorkspace.didWakeNotification:model.resume("sleep")
        case NSWorkspace.screensDidSleepNotification:model.pause("display")
        case NSWorkspace.screensDidWakeNotification:model.resume("display")
        case NSWorkspace.sessionDidResignActiveNotification:model.pause("session")
        case NSWorkspace.sessionDidBecomeActiveNotification:model.resume("session")
        case Notification.Name("com.apple.screenIsLocked"):model.pause("lock")
        case Notification.Name("com.apple.screenIsUnlocked"):model.resume("lock")
        default:break
        }
    }
    func applicationDidChangeScreenParameters(_ n:Notification){
        if model.orbEnabled {restore()}
        if panel.isVisible {resize()}
    }
    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows flag:Bool)->Bool{if model.orbEnabled && !model.rings.isEmpty {restore()}else{present(NSEvent.mouseLocation,setup:model.rows.isEmpty)};return true}
    func applicationShouldTerminate(_ sender:NSApplication)->NSApplication.TerminateReply{
        if model.stopping{return .terminateNow}
        model.stopping=true
        changes.stop()
        screenCheck?.invalidate();tuckTask?.cancel();cancelHover()
        if let monitor {NSEvent.removeMonitor(monitor)}
        if let localMonitor {NSEvent.removeMonitor(localMonitor)}
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        NotificationCenter.default.removeObserver(self)
        model.timer?.invalidate()
        DistributedNotificationCenter.default().removeObserver(self)
        model.cancelLogin()
        model.status={}
        model.signedIn={}
        item.button?.isEnabled=false
        panel.orderOut(nil)
        ball.orderOut(nil)
        QuotaProcesses.shared.stop()
        return .terminateNow
    }
    func displayID(_ s:NSScreen)->Int{(s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.intValue ?? 0}
    var stackCount = -1
    var lastSize:Double = 0
    var lastEnabled=false
    var lastAutoTuck=false
    var lastIdleFade=false
    var lastFullScreen=false
    var lastSizing=BubbleSizing()
    func syncStack(){
        let desired:NSAppearance.Name=model.lightTheme ? .aqua:.darkAqua
        for window in [panel,ball] where window.appearance?.name != desired {
            window.appearance=NSAppearance(named:desired)
        }
        let count=model.rings.count
        if let h=ball.contentView as? Handle {
            if h.dragging && NSEvent.pressedMouseButtons != 0 {return}
        }
        if let id=hoverID {
            if !model.hoverEnabled || ringAt(pointerPosition())?.0 != id { cancelHover() }
            else if preview.isVisible,let (_,y)=ringAt(pointerPosition()){openPreview(id,y:y)}
        }
        if lastIdleFade != model.idleFade {
            lastIdleFade=model.idleFade
            reveal()
            queueTuck()
        }
        let layoutChanged=lastSizing != model.sizing
        lastSizing=model.sizing
        if stackCount != count || lastSize != model.diameter || lastEnabled != model.orbEnabled || lastAutoTuck != model.autoTuck || lastFullScreen != model.hideInFullScreen {
            lastAutoTuck=model.autoTuck
            lastFullScreen=model.hideInFullScreen
            lastSize=model.diameter
            lastEnabled=model.orbEnabled
            stackCount=count
            restore()
            if panel.isVisible && anchor==nil && model.orbEnabled {resize()}
        }
        if layoutChanged && panel.isVisible {resize()}
    }
    func restore(){
        guard !model.stopping else{return}
        cancelHover();reveal()
        updateScreenChecks()
        if !model.autoTuck {model.tucked=false}
        guard model.orbEnabled,!model.rings.isEmpty,let s=orbDisplay else {ball.orderOut(nil);return}
        if model.hideInFullScreen && fullScreenDetector(CGDirectDisplayID(displayID(s))){
            if panel.isVisible && anchor==nil {panel.orderOut(nil)}
            ball.orderOut(nil)
            return
        }
        let fraction=(prefs.object(forKey:"orbY") as? Double) ?? 0.58
        let cap=DockSizing.capacity(height:s.visibleFrame.height-16,scale:model.scale)
        if model.capacity != cap {model.capacity=cap}
        model.page=min(model.page,max(0,model.rings.count-cap))
        model.left=prefs.bool(forKey:"orbLeft")
        expandedFrame=Layout.orb(in:s.visibleFrame,left:prefs.bool(forKey:"orbLeft"),fraction:fraction,count:min(cap,model.rings.count),scale:model.scale)
        ball.setFrame(model.tucked ? OrbLayout.tab(expandedFrame,left:model.left) : expandedFrame,display:true)
        ball.orderFrontRegardless()
        queueTuck()
    }
    func handle(_ point:NSPoint?){
        if let p=point,let s=NSScreen.screens.first(where:{$0.frame.contains(p)}) ?? ball.screen {
            let f=s.visibleFrame
            let fraction=Layout.clamp((ball.frame.minY-f.minY-8)/max(f.height-ball.frame.height-16,1),0,1)
            prefs.set(displayID(s),forKey:"orbScreen")
            prefs.set(p.x<f.midX,forKey:"orbLeft")
            prefs.set(fraction,forKey:"orbY")
            restore()
            if panel.isVisible {
                if anchor==nil {resize()}else{panel.orderOut(nil)}
            }
        }else if panel.isVisible && anchor==nil {panel.orderOut(nil)}
        else{present(nil)}
    }
    func resize(){
        guard let s=screen else{return}
        let frame=Layout.list(in:s.visibleFrame,menuX:anchor?.x,ball:ball.frame,height:height,sizing:model.sizing)
        if panel.frame != frame {panel.setFrame(frame,display:true)}
    }
    func present(_ position:NSPoint?,setup:Bool=false){
        #if !SMOKE
        model.refresh(.open)
        #endif
        cancelHover();reveal()
        model.updateSeason()
        anchor=position
        generation+=1
        let key=generation
        let menu=position != nil
        let view=Dashboard(model:model,compact:menu,resize:{[weak self] h in
            DispatchQueue.main.async {
                guard let self=self,self.generation==key,self.height != h else{return}
                self.height=h
                self.resize()
            }
        },toggle:{[weak self] in
            self?.panel.orderOut(nil)

        },manage:setup).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.top)
            .background(panelSurface).clipShape(RoundedRectangle(cornerRadius:19,style:.continuous))
            .overlay(RoundedRectangle(cornerRadius:19,style:.continuous).strokeBorder(.primary.opacity(0.22),lineWidth:0.7).allowsHitTesting(false))
        let host=NSHostingView(rootView:view)
        host.sizingOptions=[]
        panel.contentView=host
        panel.level = .floating
        resize()
        panel.orderFrontRegardless()
        panel.makeKey()
        occlusionChanged()
    }
    func statusMenu()->NSMenu {
        let menu=NSMenu()
        let orb=menu.addItem(withTitle:model.orbEnabled ? "隐藏悬浮球":"显示悬浮球",action:#selector(toggleOrb),keyEquivalent:"")
        orb.target=self
        menu.addItem(.separator())
        let quit=menu.addItem(withTitle:"退出 QuotaLens",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
        quit.target=NSApp
        return menu
    }
    @objc func toggleOrb(){model.orbEnabled.toggle()}
    @objc func show(){
        if NSApp.currentEvent?.type == .rightMouseUp {
            panel.orderOut(nil)
            guard let button=item.button else{return}
            statusMenu().popUp(positioning:nil,at:NSPoint(x:button.bounds.minX,y:button.bounds.maxY),in:button)
        }else if panel.isVisible && anchor != nil {panel.orderOut(nil)}
        else {present(NSEvent.mouseLocation,setup:model.rows.isEmpty || model.login || !model.notice.isEmpty)}
    }
}
