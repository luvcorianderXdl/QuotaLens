import Foundation
@main struct Tests {
    static func main() async {
        let limits=decodeCodex(["primary":["usedPercent":12.5,"windowDurationMins":300] as JSON,"secondary":["usedPercent":100.0,"windowDurationMins":10080] as JSON])
        precondition(limits.map{$0.percent}==[87.5,0])
        let a=Account(service:"Codex",name:"first@example.org",workspace:"a",limits:limits,stamp:Date())
        var b=a
        b.workspace="b"
        var c=a
        c.name="second@example.org"
        let rows=merge([a,b,c,a],previous:[])
        precondition(rows.count==3 && rows.allSatisfy{$0.live})
        let next=merge([a],previous:rows)
        precondition(next.filter{$0.live}.count==1)
        let group:JSON=["name":"Gemini Models","buckets":[["window":"weekly","remaining_fraction":0.845],["window":"5h","remaining_fraction":0.0]]]
        let json:JSON=["command":["data":["groups":[group]]],"response":"Claude and GPT models\tFive Hour Limit Remaining\t98%\t\nGemini Models\tWeekly Limit Remaining\t42%\t"]
        var g=agyDecode(json,email:"one@example.org")
        precondition(g.limits.count==3 && g.limits[0].percent==84.5 && g.limits[1].percent==0 && g.limits[2].percent==98)
        precondition(g.gaps==["Claude / GPT · 每周"])
        g.stamp=Date()
        var alt=g
        alt.name="another@example.org"
        let switched=merge([alt],previous:[g])
        precondition(switched.count==2 && switched.filter{$0.live}.count==1 && switched.first?.name==alt.name)
        precondition(!managedHome("/tmp/not-a-login") && !managedHome(support+"/Logins/../other"))
        let disconnected=await checkConnections(["/tmp/anything"])
        precondition(disconnected.rows.isEmpty && disconnected.errors.isEmpty)
        let first=agyRoot+UUID().uuidString
        let second=agyRoot+UUID().uuidString
        let cli="/opt/homebrew/bin/agy"
        let one=try! agyEnvironment(cli,source:first)
        let two=try! agyEnvironment(cli,source:second)
        precondition(one["HOME"]==first && two["HOME"]==second && one["HOME"] != two["HOME"])
        precondition(!managedAgy(agyRoot+"../.gemini") && !managedAgy(home))
        precondition(merge([g,g,alt],previous:[]).count==2)
        print("PASS: two independent homes, account deduplication and path validation")
        print("PASS: CLI quota formats, partial response, isolated workspaces, offline switch, no connections")
    }
}
