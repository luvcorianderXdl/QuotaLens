import Foundation

enum AlertKind:String,CaseIterable,Codable {
    case low20,low10,empty,reset,failed,auth
    static let defaults=Set(allCases).subtracting([.low20])
    var title:String {
        switch self {
        case .low20:return "剩余低于 20%"
        case .low10:return "剩余低于 10%"
        case .empty:return "额度耗尽"
        case .reset:return "额度已重置"
        case .failed:return "连续 3 次刷新失败"
        case .auth:return "登录失效或授权异常"
        }
    }
}
struct QuotaAlert {
    let kind:AlertKind
    let message:String
}

extension Account {
    mutating func alerts(enabled:Set<AlertKind>,at now:Date)->[QuotaAlert] {
        guard isLive(at:now),let sample=stamp else{return []}
        var result=[QuotaAlert]()
        var windows=alertWindows ?? [:]
        for q in limits where q.inferred != true && (0...100).contains(q.percent) {
            if let end=q.reset,end<=sample {continue}
            let old=windows[q.label]
            var window=old ?? AlertWindow(reset:q.reset,remaining:q.percent)
            let passed=window.reset.map{$0<=sample} ?? false
            let advanced=passed && q.reset != nil
            let recovered=old != nil && q.percent>window.remaining &&
                (passed || (window.reset==nil && q.percent==100))
            if advanced || recovered {
                window=AlertWindow(reset:q.reset,remaining:q.percent)
                if enabled.contains(.reset) && old?.remaining != 100 {
                    result.append(QuotaAlert(kind:.reset,message:q.label+" 已重置，剩余 "+q.value))
                }
            }
            if let end=q.reset {window.reset=end}
            window.remaining=q.percent
            // If one reading crosses multiple thresholds, deliver only the most urgent enabled one.
            let band=q.percent==0 ? 0:q.percent<10 ? 10:q.percent<20 ? 20:100
            if band<window.lowestBand {
                let choices:[(Int,AlertKind)]=[(0,.empty),(10,.low10),(20,.low20)]
                if let (_,kind)=choices.first(where:{ $0.0>=band && $0.0<window.lowestBand && enabled.contains($0.1) }){
                    let detail=kind == .empty ? " 额度耗尽":" 剩余 "+q.value
                    result.append(QuotaAlert(kind:kind,message:q.label+detail))
                }
                window.lowestBand=band
            }
            windows[q.label]=window
        }
        alertWindows=windows
        return result
    }
}

extension Account {
    func failureAlerts(previous:PollDelay?,enabled:Set<AlertKind>)->[QuotaAlert] {
        guard let delay else{return []}
        if delay.auth {
            guard previous?.auth != true,enabled.contains(.auth) else{return []}
            return [QuotaAlert(kind:.auth,message:"登录或授权异常，自动刷新已暂停。请在管理账号中核对登录。")]
        }
        guard delay.attempts==3,enabled.contains(.failed) else{return []}
        return [QuotaAlert(kind:.failed,message:"连续 3 次刷新失败。"+(delay.limited ? "请求受限，请等待重试。":"请检查网络和客户端状态。"))]
    }
}

enum AlertPermission {
    case unknown,allowed,denied,failed
}
