import Testing
@testable import Edgekeeper

@MainActor
@Suite struct DurationTests {
    @Test(arguments: [
        (0.0, "0s"),
        (5.4, "5s"),
        (59.0, "59s"),
        (60.0, "1m 0s"),
        (67.0, "1m 7s"),
        (599.0, "9m 59s"),
        (600.0, "10 min"),
        (3599.0, "59 min"),
        (3600.0, "1 h"),
        (16363.0, "4 h 32 min"),
    ])
    func formats(seconds: Double, expected: String) {
        #expect(Controller.duration(seconds) == expected)
    }
}
