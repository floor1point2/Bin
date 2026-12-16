import Testing
@testable import BinNaming

@Suite struct AlbumFolderNames {
    @Test func plain() {
        #expect(Naming.albumFolder(artist: "Culture", album: "Baldhead Bridge", edition: nil, year: "1978") == "Culture . Baldhead Bridge (1978)")
    }
    @Test func edition() {
        #expect(Naming.albumFolder(artist: "David Bowie", album: "Hours...", edition: "Expanded Edition", year: "1999")
                == "David Bowie . Hours... [Expanded Edition] (1999)")
    }
    @Test func suspect() {
        let n = Naming.albumFolder(artist: "Tree", album: "Plant a Tree or Die", edition: "", year: "1994", suspect: true)
        #expect(n == "Tree . Plant a Tree or Die (1994) [SUSPECT]")
        #expect(Naming.isSuspect(folderName: n))
        #expect(Naming.withoutSuspectSuffix(n) == "Tree . Plant a Tree or Die (1994)")
        #expect(Naming.withoutSuspectSuffix("A . B (1999)") == "A . B (1999)")
    }
    @Test func blanks() {
        #expect(Naming.albumFolder(artist: " ", album: "", edition: nil, year: nil) == "Unknown Artist . Unknown Album")
    }
    @Test func severalArtists() {
        #expect(Naming.joinArtists(["1788-L", "Tynan"]) == "1788-L, Tynan")
    }
    @Test func discFolder() {
        #expect(Naming.discFolder(1) == "Disc 1")
        #expect(Naming.discFolder(10) == "Disc 10")
    }
}

@Suite struct TrackNames {
    @Test func title() {
        #expect(Naming.trackFile(number: 1, trackCount: 12, title: "Behold I Come", artist: nil) == "01. Behold I Come.flac")
    }
    @Test func artistWhenTheyDiffer() {
        #expect(Naming.trackFile(number: 2, trackCount: 20, title: "Watch This", artist: "The Slackers") == "02. The Slackers - Watch This.flac")
    }
    @Test func threeDigits() {
        #expect(Naming.trackFile(number: 7, trackCount: 100, title: "X", artist: nil) == "007. X.flac")
        #expect(Naming.trackFile(number: 7, trackCount: 99, title: "X", artist: nil) == "07. X.flac")
    }
    @Test func untitled() {
        #expect(Naming.trackFile(number: 3, trackCount: 9, title: "", artist: nil) == "03. Track 03.flac")
    }
    @Test func differ() {
        #expect(!Naming.trackArtistsDiffer(["Culture", "Culture ", "Culture"]))
        #expect(Naming.trackArtistsDiffer(["Rancid", "The Slackers"]))
    }
    @Test func sidecars() {
        #expect(Naming.sidecarBase(artist: "Culture", album: "Baldhead Bridge", disc: nil) == "Culture - Baldhead Bridge")
        #expect(Naming.sidecarBase(artist: "David Bowie", album: "Hours...", disc: 1) == "David Bowie - Hours... (Disc 1)")
    }
}

@Suite struct OnDiskNames {
    // Open question 4, from the library survey of 2026-12-11.
    @Test func colonFollowedBySpaceIsDropped() {
        #expect(Naming.fileSystemName("Danzig . Danzig II: Lucifuge (1990)") == "Danzig . Danzig II Lucifuge (1990)")
        #expect(Naming.fileSystemName("Daft Punk . Tron: Legacy (2010)") == "Daft Punk . Tron Legacy (2010)")
    }
    @Test func colonBetweenCharactersBecomesDash() {
        #expect(Naming.fileSystemName("Global Communication . 76:14 (1994)") == "Global Communication . 76-14 (1994)")
    }
    @Test func slashShowsAsSlashInFinder() {
        // Finder shows a stored ":" as "/".
        #expect(Naming.fileSystemName("AC/DC . Back in Black (1980)") == "AC:DC . Back in Black (1980)")
    }
    @Test func questionAndQuotesKept() {
        #expect(Naming.fileSystemName("01. Who's \"That\"?.flac") == "01. Who's \"That\"?.flac")
    }
    @Test func leadingDot() {
        #expect(Naming.fileSystemName("...And Justice for All") == "And Justice for All")
    }
    @Test func long() {
        let title = String(repeating: "word ", count: 80) + "end"
        let n = Naming.fileSystemName("01. " + title + ".flac")
        #expect(n.utf8.count <= 255)
        #expect(n.hasSuffix(".flac"))
        #expect(!n.contains("wor.flac"))
        #expect(n.hasPrefix("01. word word"))
    }
    @Test func longMultibyte() {
        let n = Naming.fileSystemName(String(repeating: "é", count: 200) + ".flac")
        #expect(n.utf8.count <= 255)
        #expect(n.hasSuffix(".flac"))
    }
    // A name at the limit left no room for what is added to it afterwards: the rip failed once the disc was read.
    @Test func roomForWhatIsAdded() {
        let folder = Naming.fileSystemName(String(repeating: "word ", count: 80) + "(1999)", maxBytes: Naming.albumFolderMaxBytes)
        #expect((folder + Naming.suspectSuffix + " 12").utf8.count <= 255)
        let sidecar = Naming.fileSystemName(String(repeating: "é", count: 200), maxBytes: Naming.sidecarMaxBytes)
        #expect((sidecar + ".cue").utf8.count <= 255)
    }
    @Test func aDotInANameIsNotAnExtension() {
        let name = String(repeating: "word ", count: 60) + "Vol. 2"
        #expect(!Naming.shortened(name, maxBytes: 100).hasSuffix(". 2"))
    }
    @Test func discFolders() {
        #expect(Naming.isDiscFolder("Disc 1"))
        #expect(Naming.isDiscFolder("Disc 12"))
        #expect(Naming.isDiscFolder("Disc 1 2"))   // Keep Both
        #expect(!Naming.isDiscFolder("Disc Jockey . Album (1999)"))
        #expect(!Naming.isDiscFolder("Disc"))
        #expect(!Naming.isDiscFolder("Disc 1 [SUSPECT]"))
    }
}
