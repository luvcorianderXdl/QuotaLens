import SwiftUI

@main struct PollTests {
    @MainActor static func main() async throws {
        let t=Date()
        var time=t
        let m=Monitor()
        let key="poll-test-"+UUID().uuidString
        m.rosterKey=key
        defer {prefs.removeObject(forKey:key);prefs.removeObject(forKey:"manualOnly")}
        m.manualOnly=false
        m.now={time}
        m.activeClient={"Antigravity"}
        var a=Account(service:"Antigravity",name:"a@example.com",limits:[Limit(label:"Gemini · 每周",percent:62,reset:nil)],stamp:t,source:agySource)
        let c=Account(service:"Codex",name:"c@example.com",limits:[Limit(label:"每周",percent:77,reset:nil)],stamp:t,source:codexFile)
        m.rows=[a,c]
        var history=[[String]]()
        m.query={paths in
            history.append(paths)
            var results=[a,c].filter{paths.contains($0.source)}
            for i in results.indices{results[i].stamp=time}
            return ConnectionResult(rows:results)
        }
        func idle() async throws {
            while m.busy {try await Task.sleep(nanoseconds:1_000_000)}
        }
        time=t+179;m.refresh(.open);m.refresh(.automatic)
        precondition(!m.busy)
        time=t+180;m.refresh(.automatic);m.refresh(.open);m.refresh()
        try await idle()
        precondition(history==[[agySource]] && m.rows[1].stamp==t && m.rows[1].issue.isEmpty)
        m.refresh(.open);try await idle()
        precondition(history==[[agySource],[codexFile]])
        m.activeClient={nil}
        time=t+1079;m.refresh(.automatic);precondition(!m.busy)
        m.pause("lock");m.pause("sleep")
        time=t+1080;m.refresh(.automatic);m.resume("sleep");m.refresh(.open)
        precondition(!m.busy)
        m.resume("lock");try await idle()
        precondition(history.count==3 && history.last==[agySource,codexFile])
        a.stamp=time
        a.limits=[Limit(label:"每周",percent:1,reset:time+30)]
        m.rows[0]=a
        time=time+34;m.refresh(.automatic);precondition(!m.busy)
        time=time+1;m.refresh(.automatic);try await idle()
        m.refresh(.automatic);try await idle()
        precondition(history.count==4 && history.last==[agySource])
        let blocked=cliFailure("HTTP 429 Too Many Requests, Retry-After: 1800",now:time)!
        precondition(blocked.retryAt==time+1800)
        let dateRetry=cliFailure("Retry-After: Wed, 21 Oct 2037 07:28:00 GMT",now:time)
        precondition(dateRetry?.retryAt != nil)
        let auth=cliFailure("Error: not signed in; run 'antigravity login' to sign in")!
        m.applyRefresh(ConnectionResult(problems:[agySource:blocked,codexFile:auth]))
        time=time+1799;m.refresh(.automatic);m.refresh(.open);precondition(!m.busy)
        time=time+1;m.refresh(.automatic);try await idle()
        precondition(history.count==5 && history.last==[agySource] && m.rows[1].delay?.auth==true)
        m.applyRefresh(ConnectionResult(problems:[agySource:blocked]),requested:[agySource])
        m.refresh();try await idle()
        precondition(history.count==6 && history.last==[codexFile])
        m.manualOnly=true
        time=time+5000;m.refresh(.open);m.refresh(.automatic);m.pause("lock");m.resume("lock")
        precondition(!m.busy && history.count==6)
        let reopened=Monitor()
        reopened.rosterKey=key
        reopened.now={time}
        reopened.query={_ in fatalError("Manual mode polled on startup")}
        reopened.start()
        reopened.timer?.invalidate()
        precondition(reopened.manualOnly && !reopened.busy)
        m.refresh();try await idle()
        precondition(history.count==7 && history.last==[agySource,codexFile])
        let failure=Failure("network")
        var delay:PollDelay?
        for seconds in [180,360,720,1440,2880,3600,3600]{
            delay=PollDelay.after(failure,previous:delay,now:time)
            precondition(delay!.until==time+Double(seconds))
        }
        print("PASS foreground, background, cache, sleep/lock, coalescing, reset, retry deadlines, auth, manual, restart and backoff")
        let path=agyRoot+UUID().uuidString,cli=path+"/probe"
        let fm=FileManager.default
        try fm.createDirectory(atPath:path,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        defer{try? fm.removeItem(atPath:path)}
        try hashID(a.name).write(toFile:path+"/.quotalens-id",atomically:true,encoding:.utf8)
        let script="""
        #!/bin/sh
        echo "$*" >> commands
        case "$*" in
          'login --status') echo 'a@example.com' ;;
          'usage --json') echo 'HTTP 429 Retry-After: 2400' >&2; exit 1 ;;
          *) exit 2 ;;
        esac
        """
        try script.write(toFile:cli,atomically:true,encoding:.utf8)
        try fm.setAttributes([.posixPermissions:0o700],ofItemAtPath:cli)
        do{_=try agyQuota(cli,path);fatalError("expected rate limit")}
        catch let e as Failure {precondition(e.status==429 && e.retryAt!.timeIntervalSinceNow>2300)}
        let log=try String(contentsOfFile:path+"/commands",encoding:.utf8)
        precondition(log=="login --status\nusage --json\n")
        print("PASS CLI stderr throttling prevents immediate fallback")
    }
}
