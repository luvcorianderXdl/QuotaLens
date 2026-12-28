import Foundation
@main struct Test {
 static func main() async {
 let result=await checkConnections(Array(CommandLine.arguments.dropFirst()))
 for a in result.rows {print(a.service,a.plan,a.live,a.attempts ?? [],a.limits.map{$0.label+" "+$0.value})}
 print(Array(result.errors.values))
 }
}
