import Testing
import Foundation
@testable import StoryDockCore

/// Texts are checked with the language pinned (it.lproj / en.lproj from `Resources`), never the machine's.
@Suite struct SectionSummaryTests {
    let it = LocalizationFixture.l10n("it")
    let en = LocalizationFixture.l10n("en")

    @Test func englishTextsForEveryKind() {
        #expect(SectionSummary(tracks: [track("K1", 1, .upToDate)], l10n: en).text == "Up to date")
        #expect(SectionSummary(tracks: [track("K1", 1, .presentUnverified)], l10n: en).text == "Already on the stick")
        #expect(SectionSummary(tracks: [track("K1", 1, .missing)], l10n: en).text == "1 track to download")
        #expect(SectionSummary(tracks: [track("K1", 1, .missing), track("K1", 2, .needsUpdate)], l10n: en).text
                == "2 tracks to download")
        #expect(SectionSummary(tracks: [track("K1", 1, .sectionChanged)], l10n: en).text == "Section changed")
        #expect(SectionSummary(tracks: [track("K1", 1, .sectionChanged)], confirmed: true, l10n: en).text
                == "Confirmed: it will be downloaded again")
        #expect(SectionSummary(tracks: [], l10n: en).text == "No tracks available")
    }

    @Test func allUpToDateIsAggiornata() {
        let s = SectionSummary(tracks: [track("K1", 1, .upToDate), track("K1", 2, .upToDate)], l10n: it)
        #expect(s.text == "Aggiornata")
        #expect(s.toDownload == 0)
        #expect(!s.hasChangedSection)
        #expect(s.kind == .upToDate)
    }

    @Test func onlyPresentUnverifiedIsGiaSullaChiavetta() {
        let s = SectionSummary(tracks: [track("K1", 1, .presentUnverified), track("K1", 2, .presentUnverified)], l10n: it)
        #expect(s.text == "Già sulla chiavetta")
        #expect(s.kind == .unverified)
        #expect(s.toDownload == 0)
    }

    @Test func mixUpToDateAndUnverifiedIsGiaSullaChiavetta() {
        let s = SectionSummary(tracks: [track("K1", 1, .upToDate), track("K1", 2, .presentUnverified)], l10n: it)
        #expect(s.text == "Già sulla chiavetta")
        #expect(s.kind == .unverified)
    }

    @Test func oneMissingTrackUsesSingular() {
        let s = SectionSummary(tracks: [track("K1", 1, .missing), track("K1", 2, .upToDate)], l10n: it)
        #expect(s.text == "1 traccia da scaricare")
        #expect(s.toDownload == 1)
        #expect(s.kind == .toDownload)
    }

    @Test func singleNeedsUpdateUsesSingular() {
        let s = SectionSummary(tracks: [track("K1", 1, .needsUpdate), track("K1", 2, .upToDate)], l10n: it)
        #expect(s.text == "1 traccia da scaricare")
        #expect(s.toDownload == 1)
    }

    @Test func missingAndNeedsUpdateAreCounted() {
        let s = SectionSummary(tracks: [track("K1", 1, .missing), track("K1", 2, .needsUpdate), track("K1", 3, .upToDate)], l10n: it)
        #expect(s.text == "2 tracce da scaricare")
        #expect(s.toDownload == 2)
    }

    @Test func changedSectionWinsOverDownloads() {
        let s = SectionSummary(tracks: [track("K1", 1, .sectionChanged), track("K1", 2, .missing)], l10n: it)
        #expect(s.text == "Sezione cambiata")
        #expect(s.hasChangedSection)
        #expect(s.kind == .changed)
    }

    @Test func confirmedChangedSectionShowsConfirmedText() {
        let s = SectionSummary(tracks: [track("K1", 1, .sectionChanged), track("K1", 2, .missing)], confirmed: true, l10n: it)
        #expect(s.text == "Confermata: verrà riscaricata")
        #expect(s.kind == .confirmed)
        #expect(s.hasChangedSection)
    }

    @Test func confirmedFlagIgnoredWhenNotChanged() {
        let s = SectionSummary(tracks: [track("K1", 1, .missing)], confirmed: true, l10n: it)
        #expect(s.text == "1 traccia da scaricare")
    }

    @Test func emptySectionHasOwnText() {
        let s = SectionSummary(tracks: [], l10n: it)
        #expect(s.text == "Nessuna traccia disponibile")
        #expect(s.toDownload == 0)
        #expect(s.kind == .empty)
    }

    @Test func statusCodeAndFileNamesAreNotInSummary() {
        for l10n in [it, en] {
            let s = SectionSummary(tracks: [track("T0001", 1, .missing)], l10n: l10n)
            #expect(!s.text.contains("T0001"))
            #expect(!s.text.contains("CP"))
        }
    }
}
