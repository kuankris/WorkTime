import SwiftUI

/// 本月加班與上限（46 / 69.5 / 92 小時）
struct OvertimeLimitCard: View {
    let title: String
    /// 加班期間（顯示在標題下）
    var period: DateInterval? = nil
    let overtime: TimeInterval
    /// 加班費試算（nil = 不顯示）
    var pay: Double? = nil

    var body: some View {
        let h = overtime / 3600
        let status = OvertimeLimit.status(hours: h)
        let scale = OvertimeLimit.special
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.headline)
                    if let period {
                        let last = Calendar.current.date(byAdding: .day, value: -1, to: period.end) ?? period.end
                        Text("\(Fmt.md(period.start)) – \(Fmt.md(last))")
                            .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Text(overtime.hoursText).font(.title3.weight(.bold).monospacedDigit()).foregroundStyle(status.color)
                Text("/ \(OvertimeLimit.basic.formatted()) 小時").font(.footnote).foregroundStyle(.secondary)
            }
            GeometryReader { geo in
                let w = geo.size.width
                ZStack(alignment: .leading) {
                    Capsule().fill(Color(.systemGray5))
                    Capsule().fill(status.color)
                        .frame(width: w * min(1, h / scale))
                    ForEach([OvertimeLimit.basic, OvertimeLimit.warning], id: \.self) { mark in
                        Rectangle().fill(Color(.systemBackground)).frame(width: 2)
                            .offset(x: w * mark / scale - 1)
                    }
                }
            }
            .frame(height: 10)
            GeometryReader { geo in
                let w = geo.size.width
                ForEach([0, OvertimeLimit.basic, OvertimeLimit.warning, OvertimeLimit.special], id: \.self) { mark in
                    Text(mark.formatted())
                        .font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                        .fixedSize()
                        .position(x: min(max(w * mark / scale, 8), w - 10), y: 7)
                }
            }
            .frame(height: 14)
            Label(status.text, systemImage: h >= OvertimeLimit.basic ? "exclamationmark.triangle.fill" : "checkmark.circle")
                .font(.footnote.weight(.medium))
                .foregroundStyle(status.color)
            if let pay {
                Divider()
                HStack {
                    Text("加班費試算").font(.subheadline).foregroundStyle(.secondary)
                    Spacer()
                    Text("NT$ \(Int(pay.rounded()).formatted())").font(.subheadline.weight(.semibold).monospacedDigit())
                }
            }
        }
        .padding(16)
        .cardBackground(20)
    }
}
