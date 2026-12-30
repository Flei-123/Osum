/* SPDX-License-Identifier: GPL-2.0-only
 * Explains a job written by lib/gpu/i915/trace.fi with Mesa's batch decoder: decode <file>
 * Built and run by decode.sh inside the reference root. Exit 1: the file is broken or a command is unknown.
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "intel/compiler/brw/brw_isa_info.h"
#include "intel/decoder/intel_decoder.h"
#include "intel/dev/intel_device_info.h"

struct buffer { uint64_t at, bytes; void *data; };
struct job { uint64_t id, at, bytes, count; struct buffer *buffers; };

static struct intel_batch_decode_bo find(void *user, bool ppgtt, uint64_t address)
{
    const struct job *job = user;
    for (uint64_t i = 0; i < job->count; i++) {
        const struct buffer *b = &job->buffers[i];
        if (address >= b->at && address < b->at + b->bytes)
            return (struct intel_batch_decode_bo){ .addr = address, .size = b->at + b->bytes - address,
                                                   .map = (const char *)b->data + (address - b->at) };
    }
    return (struct intel_batch_decode_bo){ 0 };
}

static int load(const char *path, struct job *job)
{
    FILE *f = fopen(path, "rb");
    if (!f || fread(job, 8, 4, f) != 4 || job->count > 100000)
        return -1;
    job->buffers = calloc(job->count, sizeof *job->buffers);
    for (uint64_t i = 0; i < job->count; i++) {
        struct buffer *b = &job->buffers[i];
        if (fread(b, 8, 2, f) != 2 || !(b->data = malloc(b->bytes)) || fread(b->data, 1, b->bytes, f) != b->bytes)
            return -1;
    }
    fclose(f);
    return 0;
}

int main(int argc, char **argv)
{
    struct job job;
    struct intel_device_info info;
    struct intel_batch_decode_ctx ctx;
    struct brw_isa_info isa;
    if (argc < 2 || load(argv[1], &job) < 0 || !intel_get_device_info_from_pci_id(job.id, &info)) {
        fprintf(stderr, "decode: cannot read %s\n", argc < 2 ? "nothing" : argv[1]);
        return 1;
    }
    brw_init_isa_info(&isa, &info);
    intel_batch_decode_ctx_init_brw(&ctx, &isa, &info, stdout, INTEL_BATCH_DECODE_FULL | INTEL_BATCH_DECODE_OFFSETS | INTEL_BATCH_DECODE_FLOATS,
                                    NULL, find, NULL, &job);
    struct intel_batch_decode_bo batch = find(&job, true, job.at);
    if (!batch.map)
        return 1;
    intel_print_batch(&ctx, batch.map, job.bytes, job.at, false);
    intel_batch_decode_ctx_finish(&ctx);
    return 0;
}
