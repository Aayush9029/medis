import Charts
import MedisFeatures
import SwiftUI

struct MetricCard: View {
    let title: String
    let value: String
    let samples: [MonitorModel.Sample]
    let metric: KeyPath<MonitorModel.Sample, Double>
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.title2.weight(.semibold).monospacedDigit()).contentTransition(.numericText())
            Chart {
                LinePlot(samples, x: .value("Time", \.date), y: .value(title, metric))
                    .foregroundStyle(tint)
                    .interpolationMethod(.monotone)
            }
            .chartXAxis(.hidden)
            .chartYAxis { AxisMarks(values: .automatic(desiredCount: 2)) { AxisGridLine() } }
            .chartYScale(domain: domain)
            .frame(height: 60)
        }
        .padding(14)
        .background(.quaternary.opacity(0.4), in: .rect(cornerRadius: 14))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(value)
    }

    private var domain: ClosedRange<Double> {
        let values = samples.map { $0[keyPath: metric] }
        let low = values.min() ?? 0
        let high = values.max() ?? 1
        let margin = max((high - low) * 0.15, high * 0.02, 0.5)
        return max(low - margin, 0) ... high + margin
    }
}
