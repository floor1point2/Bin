// BinFLAC: the two things Bin does to a FLAC file after XLD's encoder has
// written it, through libFLAC. Not XLD code.
//
//  - Replace the Vorbis comment block with Bin's tags (PRD MD5). XLD's
//    XLDFlacOutputTask knows only XLD's own tag set, so the audio is written
//    by XLD and the tags by Bin.
//  - Decode the file and return the CRC-32 of its audio, the way
//    XLDTrackValidator computes the "CRC32 hash" of what was read (PRD RP13),
//    with libFLAC's MD5 check of every frame on.

#ifndef BIN_FLAC_H
#define BIN_FLAC_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/// Replaces every Vorbis comment with `comments` ("KEY=value", UTF-8) and
/// writes the file in place, using its padding when it fits.
/// Returns 0 on success, or a negative libFLAC chain status on failure.
int bin_flac_write_tags(const char *path, const char *const *comments, int count);

/// Reads the Vorbis comments into a newline-separated, malloc'd string
/// ("KEY=value\n..."). The caller frees it. Returns NULL on failure.
char *bin_flac_read_tags(const char *path);

typedef struct {
    uint32_t crc32;          // CRC-32 (IEEE) of the decoded audio as 16-bit LE interleaved samples
    uint64_t samples;        // samples per channel
    int md5_ok;              // 1 if libFLAC's MD5 check of the decoded audio passed
    int ok;                  // 1 if the whole file decoded without error
} bin_flac_decode_result;

/// Decodes the whole file. Only 16-bit stereo files are accepted.
bin_flac_decode_result bin_flac_decode(const char *path);

#ifdef __cplusplus
}
#endif

#endif
