import SwiftUI

struct SummaryView: View {
    @EnvironmentObject var model: ConverterModel
    let summary: Summary
    @State private var showWarnings = false

    var body: some View {
        Section {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: summary.problems.isEmpty ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .font(.system(size: 26))
                    .foregroundStyle(summary.problems.isEmpty ? .green : .orange)
                VStack(alignment: .leading, spacing: 3) {
                    Text(summary.problems.isEmpty ? "변환 완료" : "변환했지만 점검에서 문제가 나왔습니다").font(.headline)
                    Text(summary.output.lastPathComponent).textSelection(.enabled)
                    Text(summary.headline).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                VStack(alignment: .trailing) {
                    Button("Finder에서 보기") { model.revealOutput() }
                    Button("보고서 복사") { model.copyReport() }.buttonStyle(.link)
                }
            }

            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 6) {
                GridRow {
                    Text("트랙"); Text("언어"); Text("노트").gridColumnAlignment(.trailing)
                    Text("끄는 노트").gridColumnAlignment(.trailing); Text("내용"); Text("경고").gridColumnAlignment(.trailing)
                }
                .font(.caption).foregroundStyle(.secondary)
                Divider()
                ForEach(summary.rows) { r in
                    GridRow {
                        Text(r.name).lineLimit(1)
                        Text(r.language)
                        Text(r.language == "오디오" ? "" : "\(r.notes)").monospacedDigit()
                        Text(r.language == "오디오" ? "" : "\(r.holds)").monospacedDigit()
                        Text(r.detail).font(.callout).foregroundStyle(.secondary).lineLimit(2)
                        Text(r.warnings > 0 ? "\(r.warnings)" : "").monospacedDigit().foregroundStyle(.orange)
                    }
                }
            }

            if !summary.problems.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    Text("점검 실패: VOX Factory에서 일부 구간이 생성되지 않을 수 있습니다.").foregroundStyle(.orange)
                    ForEach(summary.problems, id: \.self) { Text("• " + $0).font(.caption.monospaced()) }
                }
            } else if summary.output.pathExtension.lowercased() == "vfp" {
                Text("점검 통과: 모든 노트가 구간 안에 있고, 정렬되어 있으며, 빈 발음이나 '-' 발음이 없고, 목소리 ID가 비어 있습니다.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            if !summary.warnings.isEmpty {
                DisclosureGroup("경고 \(summary.warnings.count)개", isExpanded: $showWarnings) {
                    ScrollView {
                        Text(summary.warnings.joined(separator: "\n"))
                            .font(.caption.monospaced())
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: 220)
                }
            }
        } header: {
            Text("결과")
        }
    }
}
