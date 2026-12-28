import Foundation
@main struct KeychainTests {
    static func main() async throws {
        let fm=FileManager.default
        let paths=(0..<2).map{_ in agyRoot+UUID().uuidString}
        defer {for path in paths {try? fm.removeItem(atPath:path)}}
        for (i,path) in paths.enumerated(){
            try fm.createDirectory(atPath:path,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
            let probe=path+"/probe"
            let script="""
            #!/bin/sh
            set -e
            test "$PWD" = "$HOME"
            if /usr/bin/security default-keychain -d user 2>&1 | /usr/bin/grep -q 'could not be found'; then exit 42; fi
            if /usr/bin/security help >/dev/null 2>&1; then exit 43; fi
            case "$*" in
              login) echo active > session ;;
              'login --status') test -s session; echo 'test\(i)@example.org' ;;
              'usage --json') test -s session; echo renewed > session; echo '{}' ;;
              usage) test "$(cat session)" = renewed; echo 'ok' ;;
            esac
            """
            try script.write(toFile:probe,atomically:true,encoding:.utf8)
            try fm.setAttributes([.posixPermissions:0o700],ofItemAtPath:probe)
            _=try agyOutput(probe,["login"],path)
            try linkAgy(probe,path)
            _=try agyOutput(probe,["usage","--json"],path)
            let value=try agyOutput(probe,["usage"],path)
            precondition(String(decoding:value,as:UTF8.self)=="ok\n")
        }
        try fm.removeItem(atPath:paths[0]+"/session")
        let first=try? agyIdentity(paths[0]+"/probe",paths[0])
        let second=try agyIdentity(paths[1]+"/probe",paths[1])
        precondition(first==nil && second=="test1@example.org")
        print("PASS: two file sessions, keychain command denied, login/status/usage, one revoked")
    }
}
