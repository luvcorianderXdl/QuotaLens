import Foundation

struct CleanError:LocalizedError {
    var errorDescription:String? {message}
    let message:String
    init(_ message:String){self.message=message}
}

// Only fixed, app-owned paths are eligible. Never use file paths from preferences.
struct CleanupPlan {
    static let domain="local.xdl.QuotaLens"
    let library:URL
    let domain:String
    private let fm=FileManager.default
    init(library:URL,domain:String=Self.domain){
        self.library=library.standardizedFileURL
        self.domain=domain
    }
    var base:URL{library.appendingPathComponent("Application Support/QuotaLens")}
    var preference:URL{library.appendingPathComponent("Preferences/"+domain+".plist")}
    var auxiliary:[URL]{
        ["Caches/"+domain,"HTTPStorages/"+domain,"HTTPStorages/"+domain+".binarycookies",
         "Saved Application State/"+domain+".savedState","WebKit/"+domain,"Cookies/"+domain+".binarycookies"].map{library.appendingPathComponent($0)}
    }
    private func check(_ path:URL)throws{
        let root=library.resolvingSymlinksInPath().path
        guard path.path.hasPrefix(library.path+"/"),root==library.path,
              path.resolvingSymlinksInPath().path==path.path,
              (try? fm.destinationOfSymbolicLink(atPath:path.path))==nil else{
            throw CleanError("为保护其他文件，已跳过符号链接或异常路径。\n"+path.path)
        }
    }
    func targets() throws ->[URL]{
        try check(base)
        try check(preference)
        var list=auxiliary+[base.appendingPathComponent("usage-v1.json")]
        for suffix in ["","-journal","-shm","-wal"] {list.append(base.appendingPathComponent("quota-v1.sqlite"+suffix))}
        for parent in ["Logins","Antigravity"]{
            let dir=base.appendingPathComponent(parent)
            try check(dir)
            if fm.fileExists(atPath:dir.path){
                for name in try fm.contentsOfDirectory(atPath:dir.path) {
                    let entry=dir.appendingPathComponent(name)
                    if UUID(uuidString:entry.lastPathComponent) != nil {
                        try check(entry)
                        guard try entry.resourceValues(forKeys:[.isDirectoryKey]).isDirectory==true else{
                            throw CleanError("独立登录目录类型异常。\n"+entry.path)
                        }
                        list.append(entry)
                    }
                }
            }
        }
        for file in list {try check(file)}
        return list.filter{fm.fileExists(atPath:$0.path)}
    }
    func run() throws -> [String] {
        let files=try targets()
        let defaults=UserDefaults.standard
        defaults.removePersistentDomain(forName:domain)
        guard defaults.synchronize() else{throw CleanError("偏好设置同步失败，请关闭 QuotaLens 后重试。")}
        for path in files+[preference] {
            try check(path)
            if fm.fileExists(atPath:path.path){try fm.removeItem(at:path)}
        }
        for dir in [base.appendingPathComponent("Antigravity"),base.appendingPathComponent("Logins"),base] {
            try check(dir)
            if fm.fileExists(atPath:dir.path),try fm.contentsOfDirectory(atPath:dir.path).isEmpty {
                // rmdir cannot recursively remove files added by another process.
                guard rmdir(dir.path)==0 || errno==ENOENT else{throw CleanError("无法移除目录。\n"+dir.path)}
            }
        }
        guard try targets().isEmpty,!fm.fileExists(atPath:preference.path),
              defaults.persistentDomain(forName:domain)?.isEmpty != false else{
            throw CleanError("检测到数据被重新写入，请退出所有 QuotaLens 实例后重试。")
        }
        return fm.fileExists(atPath:base.path) ? [base.path]:[]
    }
}
