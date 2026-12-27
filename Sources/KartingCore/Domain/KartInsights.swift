extension KartPaceAdjustment {
    /// One source and layout in a kart's detail view. Exchanges are newest first.
    public struct Insight: Sendable {
        public let benchmark: Benchmark
        /// Both driver differences and the average are relative to the selected kart.
        public let swaps: [Crossovers.Swap]
        public let rotations: [Crossovers.Rotation]
    }

    /// Opt-in, batched over the fleet. Only return groups with a three-driver reference,
    /// a daily plot or an exchange. No additional results are needed from the provider.
    public static func insights(samples: [Sample]) -> [String: [Insight]] {
        let references = benchmarks(samples: samples)
        guard !references.isEmpty else { return [:] }
        let exchanges = crossovers(samples: samples)
        var swaps = [String: [Crossovers.Swap]]()
        var rotations = [String: [Crossovers.Rotation]]()
        for swap in exchanges.swaps.reversed() {
            swaps[swap.kart, default: []].append(swap)
            swaps[swap.opponent, default: []].append(swap.reversed)
        }
        for rotation in exchanges.rotations.reversed() {
            for entry in rotation.entries {
                rotations[entry.kart, default: []].append(rotation)
            }
        }
        var result = [String: [Insight]]()
        for (kart, scopes) in references {
            for row in scopes.sorted(by: { ($0.drivers, $0.days) > ($1.drivers, $1.days) }) {
                let pairs = swaps[kart, default: []].filter {
                    $0.source == row.source && $0.configuration == row.configuration
                }
                let series = rotations[kart, default: []].filter {
                    $0.source == row.source && $0.configuration == row.configuration
                }
                guard row.threeDriverMS != nil || row.days >= 2 || !pairs.isEmpty || !series.isEmpty else { continue }
                result[kart, default: []].append(Insight(benchmark: row, swaps: pairs, rotations: series))
            }
        }
        return result
    }
}
