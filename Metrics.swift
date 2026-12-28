import SwiftUI

func usageFamily(_ fields:[Any?])->String{
    for case let raw as String in fields {
        let value=raw.lowercased()
        if value.contains("gemini"){return "Gemini"}
        if value.contains("claude") || value.contains("sonnet") || value.contains("opus") || value.contains("haiku"){return "Claude"}
        if value.contains("gpt"){return "GPT"}
        if value.hasPrefix("o3") || value.hasPrefix("o4"){return "OpenAI o 系列"}
    }
    return "未识别"
}
extension Counts {
    var cacheShare:Double?{input+cache==0 ? nil:Double(cache)/Double(input+cache)}
    func measure(_ callsOnly:Bool)->Int{callsOnly ? calls:total}
}
struct UsageRank:Identifiable {
    var id:Date
    var end:Date
    var counts:Counts
}
extension UsageReport {
    func byModel(days:Int,filter:String)->[String:Counts]{
        var models=[String:Counts]()
        let start=Calendar.current.date(byAdding:.day,value:1-days,to:Calendar.current.startOfDay(for:stamp))!
        for (provider,table) in modelHours where filter=="全部" || provider==filter {
            for (key,hours) in table{
                for (hour,c) in hours where hour>=start && hour<=stamp{
                    models[key]=(models[key] ?? Counts())+c
                }
            }
        }
        return models
    }
    func ranked(days:Int,filter:String,weekly:Bool,calls:Bool)->[UsageRank]{
        var cal=Calendar(identifier:.iso8601)
        cal.timeZone = .current
        var periods=[Date:UsageRank]()
        for slot in slots(days:days,filter:filter){
            let day=cal.startOfDay(for:slot.date)
            let key=weekly ? cal.dateInterval(of:.weekOfYear,for:day)!.start:day
            var entry=periods[key] ?? UsageRank(id:day,end:day,counts:Counts())
            entry.end=day
            entry.counts=entry.counts+slot.sum
            periods[key]=entry
        }
        return periods.values.filter{$0.counts.calls>0}.sorted{l,r in
            let a=l.counts.measure(calls),b=r.counts.measure(calls)
            return a==b ? l.id>r.id:a>b
        }
    }
}
func metricPercent(_ number:Double?)->String{
    guard let number else{return "—"}
    if number>0 && number<0.001 {return "<0.1%"}
    if number>0.999 && number<1 {return ">99.9%"}
    return String(format:"%.1f%%",number*100)
}

struct ModelStatistics:View {
    let report:UsageReport
    let days:Int
    let filter:String
    let calls:Bool
    @State private var weekly=false
    @State private var expanded=false
    private func color(_ key:String)->Color{
        switch key {
        case "GPT":return mint
        case "Gemini":return .blue
        case "Claude":return .orange
        case "OpenAI o 系列":return violet
        default:return .secondary
        }
    }
    private func share(_ key:String,_ amount:Int,_ total:Int)->some View{
        let fraction=Double(amount)/Double(max(1,total))
        return VStack(alignment:.leading,spacing:5){
            HStack{
                Text(key).fontWeight(.medium)
                Spacer()
                Text(usageText(amount,calls:calls)).foregroundStyle(.secondary)
                Text(metricPercent(fraction)).bold().foregroundStyle(color(key)).frame(minWidth:46,alignment:.trailing)
            }.font(.callout).monospacedDigit()
            GeometryReader{g in
                Capsule().fill(color(key).opacity(0.13)).overlay(alignment:.leading){
                    Capsule().fill(color(key)).frame(width:g.size.width*min(1,max(0,fraction)))
                }
            }.frame(height:4)
        }
    }
    private func label(_ item:UsageRank)->String{
        let day=timeText(item.id,"M/d")
        return item.id==item.end ? day:day+" – "+timeText(item.end,"M/d")
    }
    var body:some View {
        let models=report.byModel(days:days,filter:filter)
        let amounts=models.mapValues{$0.measure(calls)}
        let names=amounts.keys.sorted{lhs,rhs in
            let a=amounts[lhs] ?? 0,b=amounts[rhs] ?? 0
            return a==b ? lhs<rhs:a>b
        }
        let total=amounts.values.reduce(0,+)
        let ranking=report.ranked(days:days,filter:filter,weekly:weekly,calls:calls)
        if total>0 {
            VStack(alignment:.leading,spacing:12){
                HStack{
                    Text("模型用量").font(.headline)
                    Spacer()
                    Text(calls ? "按调用次数":"按 Token").font(.caption).foregroundStyle(.secondary)
                }
                ForEach(names,id:\.self){name in share(name,amounts[name] ?? 0,total)}
                if days>1 {
                    Divider()
                    HStack{
                        Text("用量排行").font(.headline)
                        Spacer()
                        Picker("周期",selection:$weekly){
                            Text("按日").tag(false)
                            Text("按周").tag(true)
                        }.pickerStyle(.segmented).labelsHidden().frame(width:112)
                    }
                    ForEach(Array(ranking.prefix(expanded ? ranking.count:3).enumerated()),id:\.element.id){index,item in
                        HStack(spacing:6){
                            Text(String(index+1)).font(.caption.bold()).foregroundStyle(index==0 ? mint:.secondary).frame(width:17)
                            Text(label(item))
                            Spacer(minLength:1)
                            Text(usageText(item.counts.measure(calls),calls:calls)).fontWeight(.semibold)
                        }.font(.callout).monospacedDigit()
                    }
                    if ranking.count>3 {
                        Button(expanded ? "收起排行":"查看全部 "+String(ranking.count)+" 项"){expanded.toggle()}.buttonStyle(.plain).foregroundStyle(mint).font(.caption)
                    }
                    if weekly {Text("按周一分组，只计算选定日期内的记录。").font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)}
                }
            }.padding(14).oledCard(17)
        }
    }
}

struct DailyAttribution {
    let date:Date
    let groups:[UsageGroup]
    static func options(_ groups:[UsageGroup],assigned:[String:String])->[Self] {
        let pending=groups.filter{assigned[$0.id]==nil}
        let byDay=Dictionary(grouping:pending){Calendar.current.startOfDay(for:$0.start)}
        return byDay.keys.sorted(by:>).compactMap{day in
            guard let entries=byDay[day],entries.count>1 else{return nil}
            return Self(date:day,groups:entries)
        }
    }
    func applying(_ owner:String,to mapping:inout [String:String])->[String:String] {
        var changes=[String:String]()
        for group in groups where mapping[group.id]==nil{
            changes[group.id]=owner
            mapping[group.id]=owner
        }
        return changes
    }
}

struct DayAssignmentControls:View {
    let groups:[UsageGroup]
    let accounts:[Account]
    @Binding var assignments:[String:String]
    @State private var undo=[String:String]()
    var body:some View {
        let options=DailyAttribution.options(groups,assigned:assignments)
        if !options.isEmpty {
            Menu {
                ForEach(options,id:\.date){day in
                    Menu(timeText(day.date,"M/d")+" · "+String(day.groups.count)+" 个会话"){
                        ForEach(accounts){account in
                            Button(account.name){
                                var next=assignments
                                undo=day.applying(account.id,to:&next)
                                assignments=next
                            }
                        }
                    }
                }
            }label:{Label("按天指定未归属会话",systemImage:"calendar")}
            .controlSize(.small)
            Text("仅在当天这些会话都使用同一账号时选择，不会覆盖已指定的会话。")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
        }
        if !undo.isEmpty{
            Button("撤销上次批量指定"){
                var next=assignments
                for (key,owner) in undo where next[key]==owner{next[key]=nil}
                assignments=next
                undo=[:]
            }.buttonStyle(.plain).foregroundStyle(mint)
        }
    }
}
