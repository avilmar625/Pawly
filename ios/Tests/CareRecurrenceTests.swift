import Foundation

@main
struct CareRecurrenceTests {
    static func main() throws {
        let path = "../app/src/test/resources/pawly-care-schedule.tsv"
        let lines = try String(contentsOfFile: path, encoding: .utf8).split(separator: "\n").dropFirst()
        precondition(!lines.isEmpty)
        for line in lines {
            let fields = line.components(separatedBy: "\t")
            precondition(fields.count == 5)
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = TimeZone(identifier: fields[3])!
            let date = fields[2].split(separator: "-").map { Int($0)! }
            let atNoon = calendar.date(from: DateComponents(year: date[0], month: date[1], day: date[2], hour: 12))!
            let task = PawlyCareTask(id: "fixture", title: "", responsible: "", frequency: fields[0], completed: false,
                                     daysOfWeek: fields[1].split(separator: ",").compactMap { Int($0) })
            guard task.isDue(on: atNoon, calendar: calendar) == (fields[4] == "true") else {
                throw NSError(domain: String(line), code: 1)
            }
        }
        print("Shared care schedule: \(lines.count) cases passed")
    }
}
