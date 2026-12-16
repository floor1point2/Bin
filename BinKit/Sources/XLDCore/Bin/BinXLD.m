//
//  BinXLD.m
//  Bin's bridge to the vendored XLD r663 ripping core.
//
//  Not XLD code. Compiled like the core: manual retain/release, with
//  XLD_Prefix.pch forced in. Each method names the XLD code it follows.
//  Nothing here reads, re-reads or checks audio itself: all of that is
//  XLDCDDARipper, cdparanoia, XLDTrackValidator and XLDAccurateRipDB (CR3).
//

#import "BinXLD.h"
#import "XLDCDDABackend.h"
#import "XLDCDDARipper.h"
#import "XLDCDDARippingSession.h"
#import "XLDCDDAResult.h"
#import "XLDAccurateRipDB.h"
#import "XLDTrack.h"
#import "XLDOutputTask.h"

NSString * const BinXLDCoreRevision = @"r663";

NSString * const BinXLDKeyTitle = XLD_METADATA_TITLE;
NSString * const BinXLDKeyArtist = XLD_METADATA_ARTIST;
NSString * const BinXLDKeyAlbum = XLD_METADATA_ALBUM;
NSString * const BinXLDKeyAlbumArtist = XLD_METADATA_ALBUMARTIST;
NSString * const BinXLDKeyGenre = XLD_METADATA_GENRE;
NSString * const BinXLDKeyDate = XLD_METADATA_DATE;
NSString * const BinXLDKeyDisc = XLD_METADATA_DISC;
NSString * const BinXLDKeyTotalDiscs = XLD_METADATA_TOTALDISCS;
NSString * const BinXLDKeyCompilation = XLD_METADATA_COMPILATION;
NSString * const BinXLDKeyCatalog = XLD_METADATA_CATALOG;

static volatile sig_atomic_t cancelFlag = 0;
void BinXLDRequestCancel(void) { cancelFlag = 1; }
BOOL BinXLDCancelRequested(void) { return cancelFlag != 0; }
void BinXLDResetCancel(void) { cancelFlag = 0; }

/* Defined by XLD's main.m, which Bin does not keep; read by
   XLDCustomClasses.m for window appearance only. */
int XLDDarkModeSupportEnabled = 0;

static NSError *BinXLDError(NSString *message)
{
	return [NSError errorWithDomain:@"BinXLD" code:1 userInfo:[NSDictionary dictionaryWithObject:message forKey:NSLocalizedDescriptionKey]];
}

static NSString *ARStatusName(XLDARStatus status)
{
	switch(status) {
		case XLDARStatusNoQuery: return @"not queried";
		case XLDARStatusNotFound: return @"not in AccurateRip";
		case XLDARStatusMatch: return @"accurate (v1)";
		case XLDARStatusDifferentPressingMatch: return @"accurate with different offset (v1)";
		case XLDARStatusMismatch: return @"mismatch";
		case XLDARStatusVer2Match: return @"accurate (v2)";
		case XLDARStatusVer2DifferentPressingMatch: return @"accurate with different offset (v2)";
		case XLDARStatusBothVerMatch: return @"accurate (v1+v2)";
		case XLDARStatusBothVerDifferentPressingMatch: return @"accurate with different offset (v1+v2)";
	}
	return @"unknown";
}

#pragma mark - Value objects

@interface BinXLDTrack ()
@property (nonatomic, readwrite) int number;
@property (nonatomic, readwrite) int64_t index;
@property (nonatomic, readwrite) int64_t gap;
@property (nonatomic, readwrite) int64_t frames;
@property (nonatomic, readwrite) BOOL isAudio;
@property (nonatomic, readwrite) BOOL preEmphasis;
@property (nonatomic, readwrite, copy) NSString *isrc;
@property (nonatomic, readwrite) BOOL digitalCopyPermitted;
@property (nonatomic, readwrite, copy) NSString *cdTextTitle;
@property (nonatomic, readwrite, copy) NSString *cdTextArtist;
@property (nonatomic, readwrite, copy) NSString *cdTextAlbum;
@property (nonatomic, readwrite, copy) NSString *cdTextAlbumArtist;
@end

@implementation BinXLDTrack
- (void)dealloc
{
	[_isrc release];
	[_cdTextTitle release];
	[_cdTextArtist release];
	[_cdTextAlbum release];
	[_cdTextAlbumArtist release];
	[super dealloc];
}
@end

@interface BinXLDTrackResult ()
@property (nonatomic, readwrite) uint32_t crc32;
@property (nonatomic, readwrite) uint32_t crc32SkipZero;
@property (nonatomic, readwrite) uint32_t crc32Test;
@property (nonatomic, readwrite) uint32_t accurateRipV1;
@property (nonatomic, readwrite) uint32_t accurateRipV2;
@property (nonatomic, readwrite) int accurateRipStatus;
@property (nonatomic, readwrite) BOOL accurateRipSettled;
@property (nonatomic, readwrite, copy) NSString *accurateRipStatusName;
@property (nonatomic, readwrite) int accurateRipV1Confidence;
@property (nonatomic, readwrite) int accurateRipV2Confidence;
@property (nonatomic, readwrite) int accurateRipTotalSubmissions;
@property (nonatomic, readwrite) int readErrors;
@property (nonatomic, readwrite) int skipped;
@property (nonatomic, readwrite) int edgeJitter;
@property (nonatomic, readwrite) int atomJitter;
@property (nonatomic, readwrite) int drift;
@property (nonatomic, readwrite) int droppedBytes;
@property (nonatomic, readwrite) int duplicatedBytes;
@property (nonatomic, readwrite) int inconsistency;
@end

@implementation BinXLDTrackResult
- (void)dealloc { [_accurateRipStatusName release]; [super dealloc]; }
@end

@interface BinXLDCacheAnalysis ()
@property (nonatomic, readwrite) int returnCode;
@property (nonatomic, readwrite) BOOL hasCache;
@property (nonatomic, readwrite) int cacheSectors;
@property (nonatomic, readwrite) int backseekFlushCapable;
@property (nonatomic, readwrite, copy) NSString *summary;
@end

@implementation BinXLDCacheAnalysis
- (void)dealloc { [_summary release]; [super dealloc]; }
@end

#pragma mark - Disc

/* Bin's progress counts from XLD's per-track statistics (read only). */
static int BinReReads(cddaRipResult *r)
{
	return r->errorCount + r->edgeJitterCount + r->atomJitterCount + r->driftCount
		+ r->droppedCount + r->duplicatedCount + r->retrySectorCount;
}

static int BinFailures(cddaRipResult *r)
{
	return r->skipCount + (int)r->inconsistency + r->damagedSectorCount;
}

@implementation BinXLDDisc
{
	NSString *_device;
	XLDCDDARippingSession *session;
	xld_cdread_t *cdread;
	NSMutableArray *trackList;   /* XLDTrack, as XLD's cue parser holds them */
	XLDAccurateRipDB *accurateRipDB;
	int accurateRipState;
	XLDCDDAResult *result;
}

/* XLDController -analyzeCacheForDrive:, without the window. */
+ (BinXLDCacheAnalysis *)analyzeCacheForDevice:(NSString *)device
{
	cache_analysis_t r;
	memset(&r, 0, sizeof(r));
	r.cache_sector_size = -1;
	r.backseek_flush_capable = -1;
	int ret = [XLDCDDARipper analyzeCacheForDrive:device result:&r delegate:nil];

	NSMutableString *out = [NSMutableString string];
	if((ret < 0) || (r.cache_sector_size < 0)) {
		[out appendString:@"Some errors occurred during analysis."];
	}
	else {
		[out appendFormat:@"Your drive seems to have a cache of %d sectors (%d Kbytes).\n",r.cache_sector_size,r.cache_sector_size*2352/1024];
		if(r.have_cache && (r.cache_sector_size > 1200))
			[out appendString:@"Your drive has a too large cache to defeat. :("];
		else if(r.backseek_flush_capable == 0)
			[out appendString:@"The cache size is small enough for cdparanoia III 10.2 engine, but backseeking doesn't seem to work for flushing cache. Please be careful with this drive."];
		else
			[out appendString:@"The cache size is small enough for cdparanoia III 10.2 engine. :)"];
	}

	BinXLDCacheAnalysis *a = [[[BinXLDCacheAnalysis alloc] init] autorelease];
	a.returnCode = ret;
	a.hasCache = r.have_cache;
	a.cacheSectors = r.cache_sector_size;
	a.backseekFlushCapable = r.backseek_flush_capable;
	a.summary = out;
	return a;
}

- (instancetype)initWithDevice:(NSString *)device error:(NSError **)error
{
	self = [super init];
	if(!self) return nil;
	_device = [device copy];
	/* XLDController -readPreGapOfDisc: */
	session = [[XLDCDDARippingSession createSessionForDevice:_device] retain];
	if([session open] == -1) {
		if(error) *error = BinXLDError([NSString stringWithFormat:@"Cannot open %@ (no audio CD, busy, or still mounted).",device]);
		[session destroy];
		[self release];
		return nil;
	}
	cdread = [session descriptor];
	trackList = [[NSMutableArray alloc] init];
	return self;
}

- (void)dealloc
{
	[self close];
	[_device release];
	[session release];
	[trackList release];
	[accurateRipDB release];
	[result release];
	[super dealloc];
}

static NSString *CString(const char *s)
{
	if(!s) return @"";
	NSString *str = [NSString stringWithUTF8String:s];
	return str ? str : @"";
}

- (NSString *)device { return _device; }
- (NSString *)vendor { return CString(cdread->vendor); }
- (NSString *)product { return CString(cdread->product); }
- (NSString *)revision { return CString(cdread->revision); }
- (NSString *)mediaType { return CString(cdread->mediaType); }
- (NSString *)driveString { return [NSString stringWithFormat:@"%s %s (revision %s)",cdread->vendor,cdread->product,cdread->revision]; }
- (int64_t)totalFrames { return 588*((int64_t)xld_cdda_disc_lastsector(cdread) + 1); }
- (NSString *)mcn { return cdread->mcn[0] ? CString(cdread->mcn) : nil; }

/* XLDController -readPreGapOfDisc:, the part between opening the session
   and handing the tracks to the disc view. */
- (NSArray<BinXLDTrack *> *)readTracksWithSubchannel:(BOOL)shouldReadSubchannel
{
	int i;
	[trackList removeAllObjects];
	for(i=1;i<=cdread->numTracks;i++) {
		XLDTrack *track = [[XLDTrack alloc] init];
		[track setIndex:xld_cdda_track_firstsector(cdread,i)*588];
		if((i==1) && ([track index] != 0)) [track setGap:(int)[track index]];
		else [track setGap:0];
		[track setFrames:cdread->tracks[i-1].length];
		[track setSeconds:(int)([track frames]/44100)];
		[[track metadata] setObject:[NSNumber numberWithInt:i] forKey:XLD_METADATA_TRACK];
		[[track metadata] setObject:[NSNumber numberWithInt:cdread->numTracks] forKey:XLD_METADATA_TOTALTRACKS];
		if(cdread->tracks[i-1].type != kTrackTypeAudio) {
			[track setEnabled:NO];
			[[track metadata] setObject:[NSNumber numberWithBool:YES] forKey:XLD_METADATA_DATATRACK];
		}
		else {
			if(cdread->tracks[i-1].preEmphasis) {
				[[track metadata] setObject:[NSNumber numberWithBool:YES] forKey:XLD_METADATA_PREEMPHASIS];
			}
			if(cdread->tracks[i-1].dcp) {
				[[track metadata] setObject:[NSNumber numberWithBool:YES] forKey:XLD_METADATA_DCP];
			}
		}
		if(cdread->tracks[i-1].metadata) [[track metadata] addEntriesFromDictionary:(NSDictionary *)cdread->tracks[i-1].metadata];
		[trackList addObject:track];
		[track release];
	}

	if(shouldReadSubchannel) {
		for(i=0;i<cdread->numTracks;i++) {
			if(cdread->tracks[i].type == kTrackTypeAudio) {
				xld_cdda_read_isrc(cdread,i+1);
				if(cdread->mcn[0]) [[[trackList objectAtIndex:i] metadata] setObject:[NSString stringWithUTF8String:cdread->mcn] forKey:XLD_METADATA_CATALOG];
				if(cdread->tracks[i].isrc[0]) [[[trackList objectAtIndex:i] metadata] setObject:[NSString stringWithUTF8String:cdread->tracks[i].isrc] forKey:XLD_METADATA_ISRC];
				if(cdread->tracks[i].preEmphasis) {
					[[[trackList objectAtIndex:i] metadata] setObject:[NSNumber numberWithBool:YES] forKey:XLD_METADATA_PREEMPHASIS];
				}
				if(cdread->tracks[i].dcp) {
					[[[trackList objectAtIndex:i] metadata] setObject:[NSNumber numberWithBool:YES] forKey:XLD_METADATA_DCP];
				}
			}
			if(i>0 && cdread->tracks[i].type == kTrackTypeAudio && cdread->tracks[i-1].type == kTrackTypeAudio) {
				xld_cdda_read_pregap(cdread,i+1);
				[(XLDTrack *)[trackList objectAtIndex:i] setGap:cdread->tracks[i].pregap*588];
				[(XLDTrack *)[trackList objectAtIndex:i-1] setFrames:[(XLDTrack *)[trackList objectAtIndex:i-1] frames] - cdread->tracks[i].pregap*588];
			}
		}
	}

	NSMutableArray *out = [NSMutableArray array];
	for(i=0;i<[trackList count];i++) {
		XLDTrack *t = [trackList objectAtIndex:i];
		BinXLDTrack *b = [[BinXLDTrack alloc] init];
		b.number = i+1;
		b.index = [t index];
		b.gap = [t gap];
		b.frames = [t frames];
		b.isAudio = (cdread->tracks[i].type == kTrackTypeAudio);
		b.preEmphasis = [[[t metadata] objectForKey:XLD_METADATA_PREEMPHASIS] boolValue];
		b.isrc = [[t metadata] objectForKey:XLD_METADATA_ISRC];
		b.digitalCopyPermitted = [[[t metadata] objectForKey:XLD_METADATA_DCP] boolValue];
		/* CD-Text, as read_cd_text stored it in the track's metadata */
		NSDictionary *text = (NSDictionary *)cdread->tracks[i].metadata;
		b.cdTextTitle = [text objectForKey:@"Title"];
		b.cdTextArtist = [text objectForKey:@"Artist"];
		b.cdTextAlbum = [text objectForKey:@"Album"];
		b.cdTextAlbumArtist = [text objectForKey:@"AlbumArtist"];
		[out addObject:b];
		[b release];
	}
	return out;
}

/* XLDCueParser -accurateRipData creates the database object and
   XLDController -beginDecode: waits for it while showing a sheet. Here the
   current run loop is run until the request ends. */
- (int)loadAccurateRipFromURL:(NSURL *)url timeout:(NSTimeInterval)timeout
{
	[accurateRipDB release];
	accurateRipDB = [[XLDAccurateRipDB alloc] initWithURL:url];
	NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:timeout];
	while([accurateRipDB state] == kXLDAccurateRipDBStatePending && [deadline timeIntervalSinceNow] > 0) {
		[[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.1]];
	}
	accurateRipState = [accurateRipDB state];
	return accurateRipState;
}

/* XLDController -beginDecode:, the block that sets up the ripping session
   and XLDCDDAResult. Extraction mode 0 (separate tracks, gaps appended to
   the previous track, HTOA included in track 1), cdparanoia mode, subchannel
   read, no ReplayGain scan. */
- (void)prepareRipWithOffset:(int)offset
                  retryCount:(int)retryCount
          checkInconsistency:(BOOL)checkInconsistency
               trustARResult:(BOOL)trustARResult
                 includeHTOA:(BOOL)includeHTOA
                 cueFileName:(NSString *)cueFileName
                       title:(NSString *)title
                      artist:(NSString *)artist
{
	XLDRipperMode ripperMode = kRipperModeParanoia;
	[session setRipperMode:ripperMode];
	[session setOffsetCorrectionValue:offset];
	[session setRetryCount:retryCount];
	/* XLDCueParser -firstAudioFrame / -lastAudioFrame with every track enabled */
	[session setFirstAudioFrame:0];
	XLDTrack *last = [trackList lastObject];
	[session setLastAudioFrame:[last index] + [last frames]];
	[session setMaxRippingSpeed:0];

	[result release];
	result = [[XLDCDDAResult alloc] initWithTrackNumber:(int)[trackList count]];
	[session setResult:result];
	[result setDeviceStr:_device];
	[result setDriveAndMediaInfoFromDescriptor:cdread];
	BOOL useAR = accurateRipDB && (accurateRipState != kXLDAccurateRipDBStateNetworkError);
	[result setRipperMode:ripperMode
		 offsetCorrention:offset
			   retryCount:retryCount
		 useAccurateRipDB:useAR
	   checkInconsistency:checkInconsistency
			trustARResult:trustARResult
		   scanReplayGain:NO
				gapStatus:(0 << 16) | (includeHTOA ? 0 : 3)];
	[result setDate:[NSDate date]];
	[result setIncludeHTOA:includeHTOA];
	[result setTOC:trackList];
	[result setTitle:title andArtist:artist];
	[result setProcessOfExistingFiles:0];
	if(cueFileName) [result setCueFileName:cueFileName];
	if(accurateRipState == kXLDAccurateRipDBStateFound) [result setAccurateRipDB:accurateRipDB];
}

/* XLDConverterTask -beginConvert and -convert, for a CD source. */
- (BOOL)ripTrack:(int)currentTrack
           index:(int64_t)index
          length:(int64_t)totalFrame
          toFile:(NSString *)path
        testMode:(BOOL)testMode
compressionLevel:(int)compressionLevel
  verifyEncoding:(BOOL)verifyEncoding
        progress:(void (^)(BinXLDReadProgress))progress
           error:(NSError **)error
{
	BOOL ok = YES;
	int totalTrack = result->trackNumber;
	XLDTrack *track = [trackList objectAtIndex:currentTrack-1];

	XLDCDDARipper *decoder = [[XLDCDDARipper alloc] init];
	[decoder setRipperMode:[session ripperMode]];
	[decoder setRetryCount:[session retryCount]];
	[decoder setOffsetCorrectionValue:[session offsetCorrectionValue]];
	[decoder setMaxSpeed:[session maxRippingSpeed]];
	if(testMode) [decoder setTestMode];
	cddaRipResult *ripResult = [result resultForIndex:currentTrack];

	if(![decoder openFile:(char *)[_device UTF8String]]) {
		[decoder closeFile];
		[decoder release];
		ripResult->pending = YES;
		if(error) *error = BinXLDError(@"Cannot open the input (XLDCDDARipper -openFile:).");
		return NO;
	}

	id <XLDOutputTask> encoderTask = nil;
	if(!testMode) {
		/* XLDFlacOutput -configurations, with Bin's fixed values (PRD RP12). */
		NSMutableDictionary *cfg = [NSMutableDictionary dictionary];
		[cfg setObject:[NSNumber numberWithInt:compressionLevel] forKey:@"CompressionLevel"];
		[cfg setObject:[NSNumber numberWithBool:verifyEncoding] forKey:@"VerifyEncoding"];
		[cfg setObject:[NSNumber numberWithBool:NO] forKey:@"OggFlac"];
		[cfg setObject:[NSNumber numberWithInt:4] forKey:@"Padding"];
		[cfg setObject:[NSNumber numberWithBool:NO] forKey:@"AllowEmbeddedCuesheet"];
		[cfg setObject:[NSNumber numberWithBool:NO] forKey:@"SetOggS"];
		[cfg setObject:[NSNumber numberWithBool:NO] forKey:@"WriteRGTags"];
		Class flac = NSClassFromString(@"XLDFlacOutputTask");
		if(!flac) {
			ok = NO;
			if(error) *error = BinXLDError(@"XLDFlacOutputTask is not linked.");
			goto finish;
		}
		encoderTask = [[flac alloc] performSelector:@selector(initWithConfigurations:) withObject:cfg];
		XLDFormat fmt;
		fmt.channels = [decoder channels];
		fmt.bps = [decoder bytesPerSample];
		fmt.samplerate = [decoder samplerate];
		fmt.isFloat = [decoder isFloat];
		[encoderTask setOutputFormat:fmt];
		[encoderTask setEnableAddTag:NO];
		if(![encoderTask openFileForOutput:path withTrackData:track]) {
			ok = NO;
			if(error) *error = BinXLDError([NSString stringWithFormat:@"Cannot open %@ for writing.",path]);
			goto finish;
		}
	}

	[decoder setResultStructure:ripResult];
	if(testMode) ripResult->testEnabled = YES;
	else {
		ripResult->enabled = YES;
		ripResult->filename = [path retain];
	}

	BOOL detectOffset = NO;
	if(!testMode && [result accurateRipDB] && (currentTrack > 0)) detectOffset = YES;
	if(!testMode && [result cueFileName]) [result addCueDirectory:[path stringByDeletingLastPathComponent] withIndex:0];

	[decoder seekToFrame:index];
	if([decoder error]) {
		ok = NO;
		if(error) *error = BinXLDError(@"Seek failure.");
		goto finish;
	}

	int samplesperloop = 8192;
	int lasttrack = 0;
	int64_t framesToCopy = totalFrame;
	int *buffer = (int *)malloc(8192 * [decoder channels] * 4);
	if(totalFrame == -1) {
		lasttrack = 1;
		framesToCopy = [decoder totalFrames] - index;
		totalFrame = framesToCopy;
	}
	else if(totalFrame == 0) {
		lasttrack = 1;
	}

	if(detectOffset) {
		if((currentTrack != 1) && (index != [session firstAudioFrame]) && ![ripResult->validator preTrackSamplesCommitted]) {
			int *tmp = malloc(2352*4*2);
			[decoder seekToFrame:index-2352];
			[decoder decodeToBufferWithoutReport:tmp frames:2352];
			[ripResult->validator commitPreTrackSamples:tmp];
			free(tmp);
		}
	}

	/* Bin's progress (not XLD's): XLD's counters for this track, from here. */
	int reReadsAtStart = BinReReads(ripResult), failuresAtStart = BinFailures(ripResult);

	/* Errors in the loop are made after it: an NSError autoreleased into
	   pool2 would be freed before the caller sees it. */
	NSString *loopFailure = nil;
	do {
		NSAutoreleasePool *pool2 = [[NSAutoreleasePool alloc] init];
		/* XLDConverterTask's stopConvert */
		if(cancelFlag) {
			ok = NO;
			ripResult->cancelled = YES;
			loopFailure = @"Cancelled.";
			[pool2 release];
			break;
		}
		if(!lasttrack && framesToCopy < samplesperloop) samplesperloop = (int)framesToCopy;
		int ret = [decoder decodeToBuffer:buffer frames:samplesperloop];
		if([decoder error]) {
			ok = NO;
			loopFailure = @"Error has occurred in the decoder.";
			[pool2 release];
			break;
		}
		if(ret > 0 && encoderTask) {
			if(![encoderTask writeBuffer:buffer frames:ret]) {
				ok = NO;
				loopFailure = @"Error has occurred in the encoder.";
				[pool2 release];
				break;
			}
		}
		framesToCopy -= ret;
		if(progress && totalFrame > 0) {
			BinXLDReadProgress p;
			p.done = totalFrame - framesToCopy;
			p.total = totalFrame;
			p.reReads = BinReReads(ripResult) - reReadsAtStart;
			p.failures = BinFailures(ripResult) - failuresAtStart;
			progress(p);
		}
		if((!lasttrack && !framesToCopy) || (lasttrack && (ret < samplesperloop)) || !ret) {
			[pool2 release];
			break;
		}
		[pool2 release];
	} while(1);
	free(buffer);
	if(loopFailure && error) *error = BinXLDError(loopFailure);

	if(ok) {
		[decoder analyzeTrackGain];
		if(currentTrack) [result commitReplayGainTagForTrack:currentTrack];
	}
	if(ok && detectOffset) {
		if((currentTrack != totalTrack) && (index+totalFrame != [session lastAudioFrame]) && ripResult->next && ripResult->next->willSkip) {
			int *tmp = malloc(2352*4*2);
			[decoder seekToFrame:index+totalFrame];
			[decoder decodeToBufferWithoutReport:tmp frames:2352];
			[ripResult->validator commitPostTrackSamples:tmp];
			free(tmp);
		}
	}

finish:
	if(encoderTask) {
		if(ok) [encoderTask finalize];
		[encoderTask closeFile];
		if(!ok && path) [[NSFileManager defaultManager] removeItemAtPath:path error:nil];
		[(id)encoderTask release];
	}
	[decoder closeFile];
	[decoder release];

	if(testMode) {
		ripResult->testFinished = YES;
	}
	else {
		ripResult->finished = YES;
		if(currentTrack) {
			cddaRipResult *topResult = [result resultForIndex:0];
			topResult->errorCount += ripResult->errorCount;
			topResult->skipCount += ripResult->skipCount;
			topResult->edgeJitterCount += ripResult->edgeJitterCount;
			topResult->atomJitterCount += ripResult->atomJitterCount;
			topResult->droppedCount += ripResult->droppedCount;
			topResult->duplicatedCount += ripResult->duplicatedCount;
			topResult->driftCount += ripResult->driftCount;
			topResult->retrySectorCount += ripResult->retrySectorCount;
			topResult->damagedSectorCount += ripResult->damagedSectorCount;
		}
	}
	return ok;
}

- (BinXLDTrackResult *)resultForTrack:(int)track
{
	return [self resultForTrack:track settleAccurateRip:YES];
}

/* XLDTrackValidator's AccurateRip getters call -finalize, which settles the
   answer once and for all; with settle NO none of them is called. */
- (BinXLDTrackResult *)resultForTrack:(int)track settleAccurateRip:(BOOL)settle
{
	cddaRipResult *r = [result resultForIndex:track];
	XLDTrackValidator *v = r->validator;
	BinXLDTrackResult *b = [[[BinXLDTrackResult alloc] init] autorelease];
	b.crc32 = [v crc32];
	b.crc32SkipZero = [v crc32EAC];
	b.crc32Test = r->testEnabled ? [v crc32Test] : 0;
	b.accurateRipSettled = settle;
	if(settle) {
		b.accurateRipV1 = [v AR1CRC];
		b.accurateRipV2 = [v AR2CRC];
		b.accurateRipStatus = [v accurateRipStatus];
		b.accurateRipStatusName = ARStatusName([v accurateRipStatus]);
		b.accurateRipV1Confidence = [v AR1Confidence];
		b.accurateRipV2Confidence = [v AR2Confidence];
		b.accurateRipTotalSubmissions = [v totalARSubmissions];
	}
	else b.accurateRipStatusName = @"";
	b.readErrors = r->errorCount;
	b.skipped = r->skipCount;
	b.edgeJitter = r->edgeJitterCount;
	b.atomJitter = r->atomJitterCount;
	b.drift = r->driftCount;
	b.droppedBytes = r->droppedCount;
	b.duplicatedBytes = r->duplicatedCount;
	b.inconsistency = r->inconsistency;
	return b;
}

- (BOOL)postTrackSamplesCommittedForTrack:(int)track
{
	if(track >= result->trackNumber) return YES;
	return [[result resultForIndex:track]->validator postTrackSamplesCommitted];
}

/* As XLDConverterTask -convert does for a track whose next track is skipped
   (see -ripTrack:), with a decoder of its own: read like the pregap check
   below, counted in no statistics. */
- (BOOL)commitPostTrackSamplesForTrack:(int)track from:(int64_t)index
{
	if(track < 1 || track >= result->trackNumber) return YES;
	XLDTrackValidator *v = [result resultForIndex:track]->validator;
	if([v postTrackSamplesCommitted]) return YES;
	if(index + 2352 > [session lastAudioFrame]) return NO;
	cddaRipResult scratch;
	memset(&scratch, 0, sizeof(scratch));
	XLDCDDARipper *decoder = [[XLDCDDARipper alloc] init];
	[decoder setRipperMode:[session ripperMode]];
	[decoder setRetryCount:[session retryCount]];
	[decoder setOffsetCorrectionValue:[session offsetCorrectionValue]];
	[decoder setTestMode];
	if(![decoder openFile:(char *)[_device UTF8String]]) {
		[decoder closeFile];
		[decoder release];
		return NO;
	}
	[decoder setResultStructure:&scratch];
	[decoder seekToFrame:index];
	BOOL ok = ![decoder error];
	if(ok) {
		int *tmp = malloc(2352*4*2);
		[decoder decodeToBufferWithoutReport:tmp frames:2352];
		ok = ![decoder error];
		if(ok) [v commitPostTrackSamples:tmp];
		free(tmp);
	}
	[decoder closeFile];
	[decoder release];
	return ok;
}

- (NSString *)logString
{
	return [result logStr];
}

- (void)setMetadata:(NSDictionary *)metadata forTrack:(int)track
{
	if(track < 1 || track > [trackList count]) return;
	[[[trackList objectAtIndex:track-1] metadata] addEntriesFromDictionary:metadata];
}

- (int)peakOfSamplesFrom:(int64_t)index length:(int64_t)length
{
	if(length <= 0) return 0;
	cddaRipResult scratch;
	memset(&scratch, 0, sizeof(scratch));
	XLDCDDARipper *decoder = [[XLDCDDARipper alloc] init];
	[decoder setRipperMode:[session ripperMode]];
	[decoder setRetryCount:[session retryCount]];
	[decoder setOffsetCorrectionValue:[session offsetCorrectionValue]];
	[decoder setTestMode];
	if(![decoder openFile:(char *)[_device UTF8String]]) {
		[decoder closeFile];
		[decoder release];
		return -1;
	}
	[decoder setResultStructure:&scratch];
	[decoder seekToFrame:index];
	int peak = 0;
	int *buf = malloc(8192*2*4);
	int64_t left = length;
	while(left > 0 && !cancelFlag) {
		int n = left > 8192 ? 8192 : (int)left;
		[decoder decodeToBufferWithoutReport:buf frames:n];
		int i;
		for(i=0;i<n*2;i++) {
			int v = buf[i] >> 16;
			if(v < 0) v = -v;
			if(v > peak) peak = v;
		}
		left -= n;
	}
	free(buf);
	[decoder closeFile];
	[decoder release];
	return peak;
}

- (void)saveCueSheet
{
	[result saveCuesheetIfNeeded];
}

- (void)close
{
	if(session && cdread) {
		[session destroy];
		cdread = NULL;
	}
}

@end
