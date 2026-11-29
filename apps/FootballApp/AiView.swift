import SwiftUI
import FootballAppCore

/// S9: helyi AI kérdés az API-n keresztül. A modell és a SearXNG is
/// lokális; a kliens csak a tokenes API-t hívja, forrásokkal együtt.
@MainActor
@Observable
final class AiModel {
    var question = ""
    var answer: AiAnswer?
    var errorText: String?
    var loading = false

    private let loader: any RuntimeInfoLoading

    init(loader: any RuntimeInfoLoading = RuntimeInfoLoader()) {
        self.loader = loader
    }

    func send() async {
        let trimmed = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            errorText = "Írj be egy kérdést."
            return
        }
        loading = true
        errorText = nil
        answer = nil
        defer { loading = false }
        do {
            let info = try loader.load()
            guard let token = info.opsToken, !token.isEmpty else {
                errorText = "Nincs ops token a helyi runtime konfigban."
                return
            }
            guard let url = URL(string: "http://127.0.0.1:\(info.port)") else {
                errorText = "Érvénytelen API-cím."
                return
            }
            answer = try await HTTPAiService(baseURL: url, opsToken: token).ask(trimmed)
        } catch {
            errorText = "A helyi AI nem érhető el: \(error.localizedDescription)"
        }
    }
}

struct AiView: View {
    @State private var model = AiModel()
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Helyi AI")
                    .font(.appText(16, weight: .semibold))
                Spacer()
                Button("Bezárás") { dismiss() }
                    .accessibilityIdentifier("ai.close")
            }
            Text("A kérdés a gépen futó modellhez megy, helyi forrásokkal. Nincs külső API-kulcs.")
                .font(.appLabel(11))
                .foregroundStyle(AppTheme.secondaryText)

            TextField("Kérdés", text: $model.question, axis: .vertical)
                .lineLimit(3...6)
                .textFieldStyle(.roundedBorder)
                .accessibilityIdentifier("ai.question")

            HStack {
                if model.loading { ProgressView().controlSize(.small) }
                Button("Kérdezés") {
                    Task { await model.send() }
                }
                .buttonStyle(.borderedProminent)
                .disabled(model.loading)
                .accessibilityIdentifier("ai.send")
                Spacer()
            }

            if let error = model.errorText {
                Text(error)
                    .font(.appLabel(11))
                    .foregroundStyle(.red)
                    .accessibilityIdentifier("ai.error")
            }

            if let answer = model.answer {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(answer.answer)
                            .font(.appText(13))
                            .textSelection(.enabled)
                            .accessibilityIdentifier("ai.answer")
                        Text("Modell: \(answer.model) · \(answer.steps) keresési lépés · források:")
                            .font(.appLabel(10))
                            .foregroundStyle(AppTheme.secondaryText)
                        ForEach(Array(answer.sources.enumerated()), id: \.offset) { index, source in
                            Link(source.title, destination: URL(string: source.url) ?? URL(string: "about:blank")!)
                                .font(.appLabel(11))
                                .accessibilityIdentifier("ai.source.\(index)")
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(20)
        .frame(width: 520, height: 560)
    }
}
