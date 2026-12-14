import Testing
@testable import StoryDockCore

@Suite struct PairConfirmationTests {
    @Test func acceptsOnlySi() {
        #expect(PairConfirmation.isConfirmed("si"))
        #expect(PairConfirmation.isConfirmed("  SI \n"))
        #expect(PairConfirmation.isConfirmed("Si"))
    }

    @Test func rejectsEverythingElse() {
        #expect(!PairConfirmation.isConfirmed(nil))
        #expect(!PairConfirmation.isConfirmed(""))
        #expect(!PairConfirmation.isConfirmed("sì"))
        #expect(!PairConfirmation.isConfirmed("s"))
        #expect(!PairConfirmation.isConfirmed("no"))
        #expect(!PairConfirmation.isConfirmed("si si"))
        #expect(!PairConfirmation.isConfirmed("yes"))
    }
}
