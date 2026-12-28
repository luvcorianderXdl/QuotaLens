import SwiftUI
@main struct AlertIntegrationTests {
    @MainActor static func main() throws {
        let m=Monitor()
        var received=[String]()
        m.deliver={name,_,events in received += events.map{name+" "+$0.kind.rawValue}}
        let now=Date()
        func sample(_ email:String,_ source:String,_ n:Double)->Account{
            Account(service:"Codex",name:email,limits:[Limit(label:"每周",percent:n,reset:now+7200)],stamp:now,source:source)
        }
        let a=sample("alice@example.com","a",35),b=sample("bob@example.com","b",35)
        m.rows=[a,b]
        m.save(a){$0.tag="工作";$0.alerts=[.low20]}
        m.save(b){$0.tag="个人"}
        func update(_ n:Double){
            m.applyRefresh(ConnectionResult(rows:[sample(a.name,"a",n),sample(b.name,"b",n)]))
        }
        update(16)
        precondition(received==["工作 · Codex low20"])
        update(8)
        precondition(received.last=="个人 · Codex low10" && received.count==2)
        m.hide(b)
        update(0)
        precondition(received.count==2)
        m.unhide()
        update(0)
        precondition(received.count==2)
        let failure=ConnectionResult(problems:["b":Failure("example",401)])
        m.applyRefresh(failure,requested:["b"])
        m.applyRefresh(failure,requested:["b"])
        precondition(received.count==3 && received.last=="个人 · Codex auth")
        m.alertsEnabled=false
        update(0)
        m.applyRefresh(failure,requested:["b"])
        precondition(received.count==3 && Monitor().subscription(a).alerts==[.low20])
        let upgrade=Monitor()
        upgrade.alertsEnabled=true
        upgrade.rows=[sample(b.name,"b",7)]
        var notices=[AlertKind]()
        upgrade.deliver={_,_,items in notices+=items.map(\.kind)}
        for _ in 0...1 {upgrade.applyRefresh(ConnectionResult(rows:[sample(b.name,"b",6)]))}
        precondition(notices==[.low10],"first confirmed low on upgrade should alert once")
        print("PASS real refresh, per-account overrides, hidden, disabled, persisted preferences and no raw email")
    }
}
