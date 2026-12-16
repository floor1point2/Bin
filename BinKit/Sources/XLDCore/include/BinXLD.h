//
//  BinXLD.h
//  Bin's bridge to the vendored XLD r663 ripping core.
//
//  Not XLD code. XLD's own headers need its prefix header (XLD_Prefix.pch)
//  and expose C structs of retained Objective-C objects and @public ivars,
//  which Swift cannot use. This header uses Foundation types only. The
//  implementation (Bin/BinXLD.m) does what XLDController.m and
//  XLDConverterTask.m did around the core, in the same order; the rip
//  sequence itself (which tracks, what length, when to fetch AccurateRip,
//  when to write the log) is decided by the caller in Swift.
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// XLD source revision the core was taken from.
extern NSString * const BinXLDCoreRevision;

/// Ask the rip in progress to stop at the next block (async-signal-safe:
/// it only sets a flag, so a SIGINT handler may call it).
void BinXLDRequestCancel(void);
BOOL BinXLDCancelRequested(void);
void BinXLDResetCancel(void);

/// XLD metadata keys (XLD_Prefix.pch), for -setMetadata:forTrack:.
extern NSString * const BinXLDKeyTitle;
extern NSString * const BinXLDKeyArtist;
extern NSString * const BinXLDKeyAlbum;
extern NSString * const BinXLDKeyAlbumArtist;
extern NSString * const BinXLDKeyGenre;
extern NSString * const BinXLDKeyDate;
extern NSString * const BinXLDKeyDisc;
extern NSString * const BinXLDKeyTotalDiscs;
extern NSString * const BinXLDKeyCompilation;
extern NSString * const BinXLDKeyCatalog;

/// Where a read has got to, after each block XLD reads (8,192 samples).
/// The counts are read from XLD's own statistics for the track
/// (cddaRipResult), counted from the start of this call; reading them
/// changes nothing in how XLD reads (CR3).
typedef struct {
    int64_t done;       // samples read so far
    int64_t total;      // samples to read
    /// Sectors cdparanoia had to read again or correct: read errors it
    /// retried, jitter, drift, dropped and duplicated bytes.
    int reReads;
    /// Sectors it gave up on (skipped) or couldn't make consistent.
    int failures;
} BinXLDReadProgress;

/// One track of the disc's table of contents, after pregap detection.
/// Frame counts are in samples (588 per sector), as XLD counts them.
@interface BinXLDTrack : NSObject
@property (nonatomic, readonly) int number;
@property (nonatomic, readonly) int64_t index;      // first sample of INDEX 01
@property (nonatomic, readonly) int64_t gap;        // pregap before INDEX 01, in samples
@property (nonatomic, readonly) int64_t frames;     // INDEX 01 to the next track's pregap
@property (nonatomic, readonly) BOOL isAudio;
@property (nonatomic, readonly) BOOL preEmphasis;
@property (nonatomic, readonly, copy, nullable) NSString *isrc;
@property (nonatomic, readonly) BOOL digitalCopyPermitted;
/// CD-Text, when the disc has it (XLDCDDABackend read_cd_text).
@property (nonatomic, readonly, copy, nullable) NSString *cdTextTitle;
@property (nonatomic, readonly, copy, nullable) NSString *cdTextArtist;
@property (nonatomic, readonly, copy, nullable) NSString *cdTextAlbum;
@property (nonatomic, readonly, copy, nullable) NSString *cdTextAlbumArtist;
@end

/// Per-track results as XLD's cddaRipResult and XLDTrackValidator hold them.
@interface BinXLDTrackResult : NSObject
@property (nonatomic, readonly) uint32_t crc32;
@property (nonatomic, readonly) uint32_t crc32SkipZero;
@property (nonatomic, readonly) uint32_t crc32Test;
@property (nonatomic, readonly) uint32_t accurateRipV1;
@property (nonatomic, readonly) uint32_t accurateRipV2;
@property (nonatomic, readonly) int accurateRipStatus;   // XLDARStatus
/// NO when the result was asked for without settling AccurateRip: the
/// AccurateRip fields are then all zero and say nothing.
@property (nonatomic, readonly) BOOL accurateRipSettled;
@property (nonatomic, readonly, copy) NSString *accurateRipStatusName;
@property (nonatomic, readonly) int accurateRipV1Confidence;
@property (nonatomic, readonly) int accurateRipV2Confidence;
@property (nonatomic, readonly) int accurateRipTotalSubmissions;
@property (nonatomic, readonly) int readErrors;
@property (nonatomic, readonly) int skipped;
@property (nonatomic, readonly) int edgeJitter;
@property (nonatomic, readonly) int atomJitter;
@property (nonatomic, readonly) int drift;
@property (nonatomic, readonly) int droppedBytes;
@property (nonatomic, readonly) int duplicatedBytes;
@property (nonatomic, readonly) int inconsistency;
@end

/// Result of XLD's drive cache measurement (XLDCDDARipper +analyzeCacheForDrive:).
@interface BinXLDCacheAnalysis : NSObject
@property (nonatomic, readonly) int returnCode;
@property (nonatomic, readonly) BOOL hasCache;
@property (nonatomic, readonly) int cacheSectors;
@property (nonatomic, readonly) int backseekFlushCapable;   // -1 unknown, 0 no, 1 yes
/// XLD's own wording for the result, as its "drive cache analysis logfile".
@property (nonatomic, readonly, copy) NSString *summary;
@end

@interface BinXLDDisc : NSObject

/// Runs XLD's cache measurement on the drive. Takes minutes; needs a disc.
+ (BinXLDCacheAnalysis *)analyzeCacheForDevice:(NSString *)device;

/// Opens the drive through an XLD ripping session (xld_cdda_open) and reads
/// the TOC, vendor, product, revision and media type. The disc must be
/// unmounted first.
- (nullable instancetype)initWithDevice:(NSString *)device error:(NSError **)error;

@property (nonatomic, readonly, copy) NSString *device;
@property (nonatomic, readonly, copy) NSString *vendor;
@property (nonatomic, readonly, copy) NSString *product;
@property (nonatomic, readonly, copy) NSString *revision;
@property (nonatomic, readonly, copy) NSString *mediaType;
/// "VENDOR PRODUCT (revision REV)", as XLD writes it in the log.
@property (nonatomic, readonly, copy) NSString *driveString;
/// Sample after the last sector of the disc: 588 * (last sector + 1).
@property (nonatomic, readonly) int64_t totalFrames;
@property (nonatomic, readonly, copy, nullable) NSString *mcn;

/// Builds the track list as XLD's -readPreGapOfDisc: does. With
/// readSubchannel, reads ISRCs, the MCN and each track's pregap from the
/// subchannel and moves the pregap from the track it belongs to onto the
/// previous track's length.
- (NSArray<BinXLDTrack *> *)readTracksWithSubchannel:(BOOL)readSubchannel;

/// Fetches the AccurateRip database for this disc (XLDAccurateRipDB), running
/// the current run loop until it answers or the timeout passes. Returns the
/// XLDAccurateRipDBState: 0 network error, 1 pending, 2 found, 3 not found.
- (int)loadAccurateRipFromURL:(NSURL *)url timeout:(NSTimeInterval)timeout;

/// Sets up the XLD ripping session and XLDCDDAResult for this disc, as
/// XLDController -beginDecode: does. Call after readTracksWithSubchannel:.
/// cdparanoia mode (kRipperModeParanoia), no C2. includeHTOA chooses XLD's
/// extraction mode: YES is mode 0 ("Analyzed, Appended": audio before track
/// 1 goes into track 1), NO is mode 3 ("Analyzed, Appended (except HTOA)",
/// stock XLD's setting on this Mac): gaps are appended to the previous
/// track either way.
- (void)prepareRipWithOffset:(int)offset
                  retryCount:(int)retryCount
          checkInconsistency:(BOOL)checkInconsistency
               trustARResult:(BOOL)trustARResult
                 includeHTOA:(BOOL)includeHTOA
                 cueFileName:(nullable NSString *)cueFileName
                       title:(NSString *)title
                      artist:(NSString *)artist;

/// Sets XLD metadata (keys above) on a track, for XLD's cue sheet writer.
- (void)setMetadata:(NSDictionary<NSString *, id> *)metadata forTrack:(int)track;

/// Reads `length` samples from sample 0 with the offset applied (cdparanoia,
/// not counted in any statistics) and returns the largest absolute sample
/// value, or -1 if the read failed. Used to tell whether the pregap before
/// track 1 holds audio (RP9).
- (int)peakOfSamplesFrom:(int64_t)index length:(int64_t)length;

/// Writes XLD's cue sheet beside the tracks (XLDCDDAResult
/// -saveCuesheetIfNeeded). Writes nothing unless every audio track was ripped.
- (void)saveCueSheet;

/// Reads one track and writes it as FLAC through XLD's XLDFlacOutputTask,
/// following XLDConverterTask -convert for a CD source. index and length
/// are in samples. With testMode the audio is read and checksummed but not
/// written (XLD's "test before copy").
- (BOOL)ripTrack:(int)track
           index:(int64_t)index
          length:(int64_t)length
          toFile:(nullable NSString *)path
       testMode:(BOOL)testMode
compressionLevel:(int)compressionLevel
  verifyEncoding:(BOOL)verifyEncoding
        progress:(nullable void (^)(BinXLDReadProgress progress))progress
           error:(NSError **)error;

/// The track's result, with AccurateRip settled (the same as
/// -resultForTrack:settleAccurateRip:YES).
- (BinXLDTrackResult *)resultForTrack:(int)track;

/// XLD's validator settles a track's AccurateRip answer once, the first time
/// it is asked, and a match at another pressing's offset needs the first
/// 2,352 samples after the track, which arrive while the next track is read.
/// With settle NO the validator is not asked: the checksums of the read and
/// the error counts are returned and the AccurateRip fields are zero. Ask
/// with YES only once -postTrackSamplesCommittedForTrack: says so, or
/// nothing more will be read.
- (BinXLDTrackResult *)resultForTrack:(int)track settleAccurateRip:(BOOL)settle;

/// Whether XLD's validator for the track holds the samples that follow it
/// (always YES for the last track, which needs none).
- (BOOL)postTrackSamplesCommittedForTrack:(int)track;

/// Reads the 2,352 samples from `index` (the sample after the track's last)
/// and hands them to the track's validator as its post-track samples, as
/// XLDConverterTask -convert does when the next track is not ripped. For a
/// track whose next track was not read in this session (a re-rip, a failed
/// read). Does nothing if they are there already. NO if the read failed.
- (BOOL)commitPostTrackSamplesForTrack:(int)track from:(int64_t)index;

/// XLD's log for the rip (XLDCDDAResult -logStr).
- (NSString *)logString;

/// Closes the drive (xld_cdda_close) and ends the session.
- (void)close;

@end

NS_ASSUME_NONNULL_END
