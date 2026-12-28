import SwiftUI
@main struct HealthTests {
    @MainActor static func main() async throws {
        let m=Monitor()
        var time=Date()
        m.now={time}
        let q=Limit(label:"每周",percent:30,reset:nil)
        let all=(0..<4).map{Account(service:"Codex",name:"test\($0)@example.org",limits:[q],stamp:time,source:String($0))}
        m.rows=all
        var requests=[[String]]()
        m.query={paths in
            requests.append(paths)
            return ConnectionResult(rows:all.filter{paths.contains($0.source)})
        }
        func wait() async throws {while m.busy{try await Task.sleep(for:.milliseconds(3))}}
        precondition(cliFailure("dial tcp: no such host")?.network==true)
        precondition(cliFailure("deadline exceeded")?.network==true)
        precondition(cliFailure("unrecognized option --json")?.message.contains("版本")==true)
        precondition(cliFailure("HTTP 429 network timeout")?.status==429)
        m.applyRefresh(ConnectionResult(problems:["0":cliFailure("connection refused")!,"1":Failure("rate",429),"2":Failure("expired",401)]),requested:["0","1","2"])
        m.networkChanged(available:false)
        m.refresh()
        precondition(!m.busy)
        m.networkChanged(available:true)
        try await wait()
        precondition(requests==[["0"]] && m.rows[0].live && m.rows[2].delay?.auth==true)
        m.refresh(only:"1");precondition(!m.busy)
        m.refresh(only:"3");try await wait()
        precondition(requests==[["0"],["3"]])
        m.identityQuery={_ in Failure("expired",401)}
        m.checkIdentity(all[3]);try await wait()
        precondition(m.rows[3].delay?.auth==true && requests.count==2)
        m.manualOnly=true
        time+=80
        m.networkChanged(available:true,routeChanged:true)
        precondition(!m.busy)
        m.manualOnly=false
        m.rows[0].limits=[Limit(label:"5 小时",percent:1,reset:Date()-5),q]
        m.save(m.rows[0]){$0.rings=Set(codexWindows)}
        m.markExpired()
        precondition(m.rings.first?.quota?.label=="每周")
        var stale=all[0]
        stale.limits=[Limit(label:"5 小时",percent:0,reset:Date()-1)]
        m.applyRefresh(ConnectionResult(rows:[stale]),requested:["0"])
        precondition(m.rows[0].delay?.auth==false && !m.rows[0].live)
        print("PASS network-only recovery, auth, rate limit, single account, identity, manual mode and expired quota")
    }
}
