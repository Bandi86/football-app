import XCTest
@testable import FootballAppCore

final class AiModelsTests: XCTestCase {
    func testAiAnswerDecodesSourcesModelAndSteps() throws {
        let json = """
        {"answer":"Válasz","sources":[{"title":"Forrás","url":"https://example.hu"}],"model":"lfm3-1.7b","steps":1}
        """.data(using: .utf8)!
        let answer = try APIDecoding.makeDecoder().decode(AiAnswer.self, from: json)
        XCTAssertEqual(answer.answer, "Válasz")
        XCTAssertEqual(answer.model, "lfm3-1.7b")
        XCTAssertEqual(answer.steps, 1)
        XCTAssertEqual(answer.sources.first?.url, "https://example.hu")
    }
}
