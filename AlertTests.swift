import Foundation

@main struct AlertTests {
    static func main() throws {
        let t=Date()
        let all=Set(AlertKind.allCases)
        var account=Account(service:"Codex",name:"demo@example.org")
        func read(_ percent:Double,at time:Date,reset:Date?,enabled:Set<AlertKind> = AlertKind.defaults)->[AlertKind] {
            account.stamp=time
            account.limits=[Limit(label:"5 小时",percent:percent,reset:reset)]
            return account.alerts(enabled:enabled,at:time).map(\.kind)
        }
        precondition(read(24,at:t,reset:t+3600).isEmpty)
        precondition(read(19,at:t+1,reset:t+3600).isEmpty)
        precondition(read(10,at:t+2,reset:t+3600).isEmpty)
        precondition(read(9,at:t+3,reset:t+3600)==[.low10])
        account=try JSONDecoder().decode(Account.self,from:JSONEncoder().encode(account))
        precondition(read(7,at:t+4,reset:t+3601).isEmpty)
        precondition(read(0,at:t+5,reset:t+3601)==[.empty])
        precondition(read(0,at:t+6,reset:t+3601).isEmpty)
        precondition(read(100,at:t+3605,reset:t+21600)==[.reset])
        precondition(read(17,at:t+3606,reset:t+21600,enabled:all)==[.low20])
        precondition(read(0,at:t+3607,reset:t+21600,enabled:all)==[.empty])
        func fail(_ code:Int?) ->[AlertKind]{
            let old=account.delay
            account.delay=PollDelay.after(Failure("fixture",code),previous:old,now:t)
            return account.failureAlerts(previous:old,enabled:all).map(\.kind)
        }
        precondition(fail(nil).isEmpty && fail(429).isEmpty)
        precondition(fail(nil)==[.failed] && fail(nil).isEmpty)
        precondition(fail(401)==[.auth] && fail(403).isEmpty)
        account.delay=nil
        precondition(fail(403)==[.auth])
        print("PASS third consecutive failure, one immediate auth alert and recovery")
        print("PASS threshold, reset, restart, de-duplication and one alert on a skipped threshold")
    }
}
