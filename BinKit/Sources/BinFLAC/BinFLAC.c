// BinFLAC: Bin's own libFLAC calls. See include/BinFLAC.h.

#include "BinFLAC.h"
#include <FLAC/metadata.h>
#include <FLAC/stream_decoder.h>
#include <stdlib.h>
#include <string.h>

int bin_flac_write_tags(const char *path, const char *const *comments, int count)
{
    FLAC__Metadata_Chain *chain = FLAC__metadata_chain_new();
    if (!chain) return -1000;
    if (!FLAC__metadata_chain_read(chain, path)) {
        int status = -(int)FLAC__metadata_chain_status(chain) - 1;
        FLAC__metadata_chain_delete(chain);
        return status;
    }
    FLAC__Metadata_Iterator *it = FLAC__metadata_iterator_new();
    FLAC__metadata_iterator_init(it, chain);
    FLAC__StreamMetadata *vc = NULL;
    do {
        FLAC__StreamMetadata *block = FLAC__metadata_iterator_get_block(it);
        if (block->type == FLAC__METADATA_TYPE_VORBIS_COMMENT) { vc = block; break; }
    } while (FLAC__metadata_iterator_next(it));

    if (!vc) {
        vc = FLAC__metadata_object_new(FLAC__METADATA_TYPE_VORBIS_COMMENT);
        FLAC__metadata_iterator_init(it, chain);
        if (!FLAC__metadata_iterator_insert_block_after(it, vc)) {
            FLAC__metadata_object_delete(vc);
            FLAC__metadata_iterator_delete(it);
            FLAC__metadata_chain_delete(chain);
            return -1001;
        }
    }
    FLAC__metadata_object_vorbiscomment_resize_comments(vc, 0);
    for (int i = 0; i < count; i++) {
        FLAC__StreamMetadata_VorbisComment_Entry entry;
        entry.entry = (FLAC__byte *)comments[i];
        entry.length = (FLAC__uint32)strlen(comments[i]);
        if (!FLAC__metadata_object_vorbiscomment_append_comment(vc, entry, true)) {
            FLAC__metadata_iterator_delete(it);
            FLAC__metadata_chain_delete(chain);
            return -1002;
        }
    }
    FLAC__metadata_iterator_delete(it);
    FLAC__metadata_chain_sort_padding(chain);
    int ok = FLAC__metadata_chain_write(chain, true, false);
    int status = ok ? 0 : -(int)FLAC__metadata_chain_status(chain) - 1;
    FLAC__metadata_chain_delete(chain);
    return status;
}

char *bin_flac_read_tags(const char *path)
{
    FLAC__StreamMetadata *tags = NULL;
    if (!FLAC__metadata_get_tags(path, &tags)) return NULL;
    size_t len = 1;
    for (FLAC__uint32 i = 0; i < tags->data.vorbis_comment.num_comments; i++)
        len += tags->data.vorbis_comment.comments[i].length + 1;
    char *out = malloc(len);
    size_t pos = 0;
    for (FLAC__uint32 i = 0; i < tags->data.vorbis_comment.num_comments; i++) {
        FLAC__StreamMetadata_VorbisComment_Entry e = tags->data.vorbis_comment.comments[i];
        memcpy(out + pos, e.entry, e.length);
        pos += e.length;
        out[pos++] = '\n';
    }
    out[pos] = 0;
    FLAC__metadata_object_delete(tags);
    return out;
}

typedef struct {
    uint32_t crc;
    uint32_t table[256];
    uint64_t samples;
    int error;
} decode_state;

static FLAC__StreamDecoderWriteStatus write_cb(const FLAC__StreamDecoder *d, const FLAC__Frame *frame,
                                               const FLAC__int32 *const buffer[], void *client)
{
    (void)d;
    decode_state *s = client;
    if (frame->header.channels != 2 || frame->header.bits_per_sample != 16) {
        s->error = 1;
        return FLAC__STREAM_DECODER_WRITE_STATUS_ABORT;
    }
    uint32_t crc = s->crc;
    for (unsigned i = 0; i < frame->header.blocksize; i++) {
        for (unsigned ch = 0; ch < 2; ch++) {
            uint16_t v = (uint16_t)(int16_t)buffer[ch][i];
            crc = s->table[(crc ^ (v & 0xff)) & 0xff] ^ (crc >> 8);
            crc = s->table[(crc ^ (v >> 8)) & 0xff] ^ (crc >> 8);
        }
    }
    s->crc = crc;
    s->samples += frame->header.blocksize;
    return FLAC__STREAM_DECODER_WRITE_STATUS_CONTINUE;
}

static void error_cb(const FLAC__StreamDecoder *d, FLAC__StreamDecoderErrorStatus status, void *client)
{
    (void)d; (void)status;
    ((decode_state *)client)->error = 1;
}

bin_flac_decode_result bin_flac_decode(const char *path)
{
    bin_flac_decode_result r = {0, 0, 0, 0};
    decode_state s;
    memset(&s, 0, sizeof(s));
    for (uint32_t i = 0; i < 256; i++) {
        uint32_t c = i;
        for (int k = 0; k < 8; k++) c = (c & 1) ? 0xEDB88320 ^ (c >> 1) : c >> 1;
        s.table[i] = c;
    }
    s.crc = 0xFFFFFFFF;
    FLAC__StreamDecoder *d = FLAC__stream_decoder_new();
    if (!d) return r;
    FLAC__stream_decoder_set_md5_checking(d, true);
    if (FLAC__stream_decoder_init_file(d, path, write_cb, NULL, error_cb, &s) != FLAC__STREAM_DECODER_INIT_STATUS_OK) {
        FLAC__stream_decoder_delete(d);
        return r;
    }
    FLAC__bool processed = FLAC__stream_decoder_process_until_end_of_stream(d);
    FLAC__bool md5 = FLAC__stream_decoder_finish(d);
    FLAC__stream_decoder_delete(d);
    r.crc32 = s.crc ^ 0xFFFFFFFF;
    r.samples = s.samples;
    r.md5_ok = md5 ? 1 : 0;
    r.ok = (processed && !s.error) ? 1 : 0;
    return r;
}
