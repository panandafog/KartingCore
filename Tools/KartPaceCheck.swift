import Foundation
import KartingCore

typealias Pace = KartPaceAdjustment

struct Run {
    let kart: String
    let driver: Int
    let heat: Int
    let day: Int
    let ms: Int
    let sample: Pace.Sample?

    init(_ line: Substring, track: RaceTrack) throws {
        let fields = line.split(separator: " ")
        let values = fields.compactMap { Int($0) }
        guard fields.count == 5, values.count == 5, values[0] > 0, values[1] >= 0,
              values[2] > 0, (0 ... 4_102_444_800).contains(values[3]), values[4] > 0 else { throw ArchiveError.format }
        kart = String(values[0])
        driver = values[1]
        heat = values[2]
        day = (values[3] + 10800) / 86400
        ms = values[4]
        if let ref = TimingProfileReference(track: track, kind: .driver, id: driver) {
            sample = .init(kart: kart, driver: .archive(ref), source: .publicArchive,
                           date: Date(timeIntervalSince1970: Double(values[3])), configuration: nil,
                           heatID: String(heat), time: ms)
        } else {
            sample = nil
        }
    }
}

struct Metric {
    var votes = 0.0
    var error = 0.0
    var weight = 0.0
    var pairs = 0

    mutating func record(_ prediction: Double, actual: Double, share: Double) {
        votes += share * (prediction == 0 ? 0.5 : prediction.sign == actual.sign ? 1 : 0)
        error += abs(prediction - actual) * share
        weight += share
        pairs += 1
    }
    var summary: String {
        guard weight > 0 else { return "—" }
        return String(format: "%5.1f%%  %6.3f  %5d", 100 * votes / weight, 100 * error / weight, pairs)
    }
}

struct Pair {
    let a: String
    let b: String
    let actual: Double
}

func pairs(_ runs: [Run]) -> [Pair] {
    let valid = Dictionary(grouping: runs, by: \.heat).values.filter { Set($0.map(\.kart)).count == 1 }
    let medians = Dictionary(grouping: valid.flatMap { $0 }, by: \.kart).mapValues { rows in
        let times = Dictionary(grouping: rows, by: \.heat).values.compactMap { $0.map(\.ms).min() }.map(Double.init).sorted()
        return (times[(times.count - 1) / 2] + times[times.count / 2]) / 2
    }.sorted { $0.key < $1.key }
    var result = [Pair]()
    for (i, a) in medians.enumerated() {
        for b in medians.dropFirst(i + 1) where a.value != b.value {
            result.append(Pair(a: a.key, b: b.key, actual: log(a.value / b.value)))
        }
    }
    return result
}

struct DirectCheck {
    var count = 0
    var votes = 0.0
    var balanced = 0.0
    var weight = 0.0

    mutating func record(_ match: Pace.HeadToHead, prediction: Double, actual: Double, share: Double) {
        func points(_ value: Double) -> Double { value == 0 ? 0.5 : value.sign == actual.sign ? 1 : 0 }
        count += 1
        votes += share * points(Double(match.gapMS))
        balanced += share * points(prediction)
        weight += share
    }
}

// Keep refits off the production path. Within each refit compare the two new groups with
// each other, never with the original group number, which can move as fleets split.
struct Sensitivity {
    typealias Fleet = [String: Pace.Score]
    let minusDriver: [Fleet]
    let minusDay: [Fleet]

    init(train: [Run]) {
        let contributors = Dictionary(grouping: train.filter { $0.driver > 0 }, by: \.driver).values.flatMap { driver in
            Dictionary(grouping: driver, by: \.day).values.filter { Set($0.map(\.kart)).count > 1 }.flatMap { $0 }
        }
        func refits(removing key: KeyPath<Run, Int>) -> [Fleet] {
            Set(contributors.map { $0[keyPath: key] }).sorted().map { id in
                let samples = contributors.compactMap { $0[keyPath: key] == id ? nil : $0.sample }
                return Pace.scores(samples: samples, method: .balanced)
            }
        }
        minusDriver = refits(removing: \.driver)
        minusDay = refits(removing: \.day)
    }

    func labels(for pair: Pair, baseline: Double) -> [String] {
        func stable(_ fits: [Fleet]) -> Bool {
            baseline != 0 && !fits.isEmpty && fits.allSatisfy { scores in
                guard let a = scores[pair.a], let b = scores[pair.b], a.group == b.group else { return false }
                return (a.percent - b.percent) * baseline > 0
            }
        }
        let driver = stable(minusDriver)
        let day = stable(minusDay)
        var labels = [driver && day ? "stable both" : "other pairs"]
        if driver { labels.append("stable driver") }
        if day { labels.append("stable day") }
        return labels
    }
}

func printCrossovers(_ rows: [Run], track: RaceTrack) {
    // Unknown drivers cannot establish a full rotation. Keep the incomplete days out
    // of this diagnostic rather than silently treating missing participants as absent.
    let omitted = Set(rows.filter { $0.sample == nil }.map(\.day))
    let samples = rows.filter { !omitted.contains($0.day) }.compactMap(\.sample)
    let result = Pace.crossovers(samples: samples)
    print("Crossovers", track.rawValue, "skipped days", omitted.count, "swaps", result.swaps.count,
          "agree", result.swaps.filter(\.agree).count, "rotations", result.rotations.count)
    let clock = DateFormatter()
    clock.locale = Locale(identifier: "en_US_POSIX")
    clock.timeZone = ArchiveTime.moscow
    clock.dateFormat = "yyyy-MM-dd HH:mm"
    for series in result.rotations {
        print("Rotation", track.rawValue, clock.string(from: series.firstStart), "to", clock.string(from: series.lastStart),
              "karts", series.entries.count, "held-out pairs", series.testedPairs, "correct", series.correctPairs,
              "predicted ties", series.predictedTies)
        for row in series.entries {
            print("  Kart", row.kart, String(format: "%+.1f ms", row.deltaMS), "rank", row.rankRange)
        }
        for match in series.pairs where match.kart == series.entries.first?.kart {
            print("  Pair", match.kart, "vs", match.opponent, "wins", match.wins, "losses", match.losses, "ties", match.ties,
                  String(format: "refit ms [%.1f, %.1f]", match.gapRangeMS.lowerBound, match.gapRangeMS.upperBound))
        }
    }
}

// Unlike a pair prediction this asks how close a historical time was to the next day's
// best observed lap. Each kart-day counts once, regardless of how many drivers turned up.
struct BenchmarkCheck {
    private var available = 0
    private var records = [Double]()
    private var threeDrivers = [Double]()
    private var dayMedians = [Double]()

    mutating func record(history: [String: [Pace.Benchmark]], today: [String: [Pace.Benchmark]]) {
        for (kart, values) in today {
            for current in values {
                guard let previous = history[kart]?.first(where: {
                    $0.source == current.source && $0.configuration == current.configuration
                }) else { continue }
                available += 1
                guard let three = previous.threeDriverMS, let median = previous.medianDailyBestMS else { continue }
                let actual = Double(current.fastestMS)
                records.append(abs(Double(previous.fastestMS) - actual))
                threeDrivers.append(abs(Double(three) - actual))
                dayMedians.append(abs(median - actual))
            }
        }
    }

    func printSummary(_ title: String) {
        print("Benchmarks", title, "covered kart-days", records.count, "of", available)
        guard !records.isEmpty else { return }
        func median(_ values: [Double]) -> Double {
            let sorted = values.sorted()
            return (sorted[(sorted.count - 1) / 2] + sorted[sorted.count / 2]) / 2
        }
        print("Median absolute error (ms)", "record", median(records), "three drivers", median(threeDrivers),
              "daily bests", median(dayMedians))
    }
}

struct Report {
    var direct: [String: DirectCheck] = [:]

    var metrics: [String: Metric] = [:]
    var available = 0
    var visits = 0
    var weight = 0.0

    mutating func test(_ visit: [Pair], scores: [Pace.Method: [String: Pace.Score]], raw: [String: [Double]],
                       matches: [String: [Pace.HeadToHead]], sensitivity: Sensitivity?) {
        guard !visit.isEmpty else { return }
        visits += 1
        available += visit.count
        let share = 1.0 / Double(visit.count)
        for pair in visit {
            guard let a = raw[pair.a], let b = raw[pair.b] else { continue }
            var predictions = [Pace.Method: Double]()
            for (method, fleet) in scores {
                guard let x = fleet[pair.a], let y = fleet[pair.b], x.group == y.group else { continue }
                predictions[method] = log1p(x.percent / 100) - log1p(y.percent / 100)
            }
            guard predictions.count == scores.count else { continue }
            if let prediction = predictions[.balanced], let sensitivity {
                for label in sensitivity.labels(for: pair, baseline: prediction) {
                    metrics[label, default: Metric()].record(prediction, actual: pair.actual, share: share)
                }
            }
            if let match = matches[pair.a]?.first(where: { $0.opponent == pair.b }), let prediction = predictions[.balanced] {
                var keys = ["any", match.drivers >= 3 ? "3+ drivers" : "1-2 drivers"]
                if let before = match.earlier, let after = match.later {
                    keys.append("both orders")
                    if min(before.gapMS, after.gapMS) < 0 && max(before.gapMS, after.gapMS) > 0 {
                        keys.append("order reversal")
                    }
                }
                for key in keys {
                    direct[key, default: DirectCheck()].record(match, prediction: prediction, actual: pair.actual, share: share)
                }
            }
            weight += share
            metrics["best", default: Metric()].record(log(a[0] / b[0]), actual: pair.actual, share: share)
            metrics["mean", default: Metric()].record(log(a[1] / b[1]), actual: pair.actual, share: share)
            metrics["equal", default: Metric()].record(0, actual: pair.actual, share: share)
            for (method, prediction) in predictions {
                metrics[method.rawValue, default: Metric()].record(prediction, actual: pair.actual, share: share)
                let support = min(scores[method]![pair.a]!.drivers, scores[method]![pair.b]!.drivers)
                let band = support < 3 ? "<3" : support < 8 ? "3-7" : "8+"
                metrics[method.rawValue + " " + band, default: Metric()].record(prediction, actual: pair.actual, share: share)
            }
        }
    }

    func printSummary(_ title: String, details: Bool = false) {
        print(title, "pilot-days", visits, "eligible pairs", available, "weighted coverage",
              visits > 0 ? String(format: "%.1f%%", 100 * weight / Double(visits)) : "—")
        for key in metrics.keys.sorted() where details || !key.contains(" ") {
            print(key.padding(toLength: 18, withPad: " ", startingAt: 0), metrics[key]!.summary)
        }
        for key in direct.keys.sorted() {
            guard let item = direct[key], item.weight > 0 else { continue }
            print("Direct", key, item.count, String(format: "pairs, median %.1f%% vs balanced %.1f%%",
                                                    100 * item.votes / item.weight, 100 * item.balanced / item.weight))
        }
    }
}

// Leave one contributing driver or heat out. Compare the original leading three in the
// largest fleet with the leaders of the surviving component. Missing leaders count as lost.
struct Stability {
    var runs = 0
    var retained = 0

    mutating func check(_ train: [Run], scores: [String: Pace.Score], method: Pace.Method, remove: KeyPath<Run, Int>) {
        let baseline = scores.filter { $0.value.group == 1 }
        guard baseline.count >= 4 else { return }
        func leaders(_ fleet: [String: Pace.Score]) -> Set<String> {
            Set(fleet.sorted { ($0.value.percent, $0.key) < ($1.value.percent, $1.key) }.prefix(3).map(\.key))
        }
        let top = leaders(baseline)
        let relevant = train.filter { baseline[$0.kart] != nil && $0.driver > 0 }
        let contributors = Dictionary(grouping: relevant, by: \.driver).values.flatMap { visits in
            Dictionary(grouping: visits, by: \.day).values.filter { !pairs($0).isEmpty }.flatMap { $0 }
        }
        for id in Set(contributors.map { $0[keyPath: remove] }) {
            let reduced = relevant.filter { $0[keyPath: remove] != id }.compactMap(\.sample)
            let newFleet = Pace.scores(samples: reduced, method: method).filter { $0.value.group == 1 }
            retained += top.intersection(leaders(newFleet)).count
            runs += 1
        }
    }
}

func dayIndex(_ text: String) -> Int? {
    guard let date = ArchiveTime.date(text, format: "yyyy-MM-dd") else { return nil }
    return Int((date.timeIntervalSince1970 + 10800) / 86400)
}

let args = CommandLine.arguments
guard args.count >= 4, let start = dayIndex(args[2]), let end = dayIndex(args[3]), start <= end else {
    print("Usage: KartPaceCheck DIRECTORY YYYY-MM-DD YYYY-MM-DD [--stability] [--trends] [--crossovers] [--sensitivity] [--benchmarks]")
    exit(2)
}
print("Method              correct  log MAE  pairs")
var total = Report()
var allBenchmarks = BenchmarkCheck()
var stability = [String: Stability]()
for track in RaceTrack.allCases where track != .primo {
    let file = URL(fileURLWithPath: args[1]).appending(path: track.rawValue + ".txt")
    let runs = try String(contentsOf: file, encoding: .utf8).split(separator: "\n").map { try Run($0, track: track) }
    if args.contains("--crossovers") {
        printCrossovers(runs.filter { (start...end).contains($0.day) }, track: track)
    }
    if args.contains("--trends") {
        let nextMorning = Date(timeIntervalSince1970: Double((end + 1) * 86400 - 10800))
        for period in [TimingPeriod.week, .fortnight] {
            let fleet = Pace.trends(samples: runs.compactMap(\.sample), period: period, now: nextMorning)
            print("Trends", track.rawValue, period.rawValue, "with peers", fleet.count,
                  "with matched windows", fleet.values.compactMap(\.change).count)
            for kart in fleet.keys.sorted() {
                guard let change = fleet[kart]?.change else { continue }
                print("Shift", track.rawValue, period.rawValue, kart, change.percent, "drivers",
                      change.earlierDrivers, change.recentDrivers, "agreement", change.agreeing, "of", change.opponents)
            }
        }
    }
    var report = Report()
    var benchmarks = BenchmarkCheck()
    for day in start...end {
        let train = runs.filter { (day - 7 ..< day).contains($0.day) }
        let samples = train.compactMap(\.sample)
        if args.contains("--benchmarks") {
            let history = Pace.benchmarks(samples: samples)
            let today = Pace.benchmarks(samples: runs.filter { $0.day == day }.compactMap(\.sample))
            benchmarks.record(history: history, today: today)
            allBenchmarks.record(history: history, today: today)
        }
        let matches = Pace.headToHead(samples: samples)
        let scores = Dictionary(uniqueKeysWithValues: Pace.Method.allCases.map { ($0, Pace.scores(samples: samples, method: $0)) })
        if args.contains("--stability") && day == end {
            for method in Pace.Method.allCases {
                for (unit, key) in [("driver", \Run.driver), ("heat", \Run.heat)] {
                    let name = method.rawValue + " minus one " + unit
                    stability[name, default: Stability()].check(train, scores: scores[method]!, method: method, remove: key)
                }
            }
        }
        let raw = Dictionary(grouping: train, by: \.kart).mapValues { rows in
            let times = Dictionary(grouping: rows, by: \.heat).values.compactMap { $0.map(\.ms).min() }.map(Double.init)
            return [times.min()!, (times.reduce(0, +) / Double(times.count)).rounded()]
        }
        let tests = Dictionary(grouping: runs.filter { $0.day == day && $0.driver > 0 }, by: \.driver)
        let sensitivity = args.contains("--sensitivity") && !tests.isEmpty ? Sensitivity(train: train) : nil
        for driver in tests.keys.sorted() {
            let visit = pairs(tests[driver]!)
            report.test(visit, scores: scores, raw: raw, matches: matches, sensitivity: sensitivity)
            total.test(visit, scores: scores, raw: raw, matches: matches, sensitivity: sensitivity)
        }
    }
    report.printSummary(track.rawValue)
    if args.contains("--benchmarks") { benchmarks.printSummary(track.rawValue) }
}
total.printSummary("All clubs", details: true)
if args.contains("--benchmarks") { allBenchmarks.printSummary("All clubs") }

for method in stability.keys.sorted() {
    guard let check = stability[method], check.runs > 0 else { continue }
    print(method, "top 3 retained", String(format: "%.1f%%", 100 * Double(check.retained) / Double(check.runs * 3)), "trials", check.runs)
}
