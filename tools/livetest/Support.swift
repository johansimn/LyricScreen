// Stand-in for the app's StyleKit type when LiveCaptions.swift is compiled standalone for tests.
// The app build does not include this file.
enum FrameDemand: Sendable, Equatable {
    case idle(until: Double?)
    case animating(fps: Float)
}
