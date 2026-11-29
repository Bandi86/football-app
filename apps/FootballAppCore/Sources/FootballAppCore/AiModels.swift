import Foundation

/// Egy ellenőrizhető forrás a helyi AI válasz mögött.
public struct AiSource: Decodable, Equatable, Sendable {
    public let title: String
    public let url: String
}

/// A `POST /v1/ai/ask` válasza: a modell szövege, források, modellnév,
/// és a tool-hurok lépéseinek száma (nem a források száma).
public struct AiAnswer: Decodable, Equatable, Sendable {
    public let answer: String
    public let sources: [AiSource]
    public let model: String
    public let steps: Int
}
