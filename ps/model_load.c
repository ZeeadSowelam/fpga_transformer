#define _POSIX_C_SOURCE 200809L
#include <inttypes.h>
#include <stdlib.h>
#include <string.h>
#include "board_config.h"
#include "model_config.h"
#include "model_memory.h"
#include "reserved_memory.h"
#include "uio_control.h"

int main(int argc,char **argv) {
    if (argc!=4 || (strcmp(argv[1],"load") && strcmp(argv[1],"verify"))) {
        fprintf(stderr,"Usage: %s load|verify model.bin results.json\n",argv[0]); return EXIT_FAILURE;
    }
    int loading=!strcmp(argv[1],"load");
    FILE *file=fopen(argv[2],"rb");
    if (!file) fail("open model image");
    check_model_file(file);
    open_control();
    require(rd(0)==0x424e5431 && rd(4)==1 && (rd(8)&12)==12,"Matrix/DDR firmware missing");
    require(!(rd(0x204)&1) && !(rd(0x104)&1) && !(rd(0x304)&1) &&
            (!(rd(8)&512) || !(rd(0x404)&1)),
            "DDR engine active; reload firmware before model loading");
    require(BITNET_MODEL_BYTES<=BITNET_MODEL_KV_OFFSET && BITNET_MODEL_BYTES<=BITNET_SCRATCH_BASE-BITNET_DDR_BASE,
            "Model overlaps mutable DDR regions");
    volatile uint32_t *memory=map_reserved_region(0,BITNET_MODEL_BYTES,loading);
    double write_seconds=loading ? write_model(file,memory) : 0;
    double verify_seconds=compare_model(file,memory,loading);
    if (loading) publish_model(file,memory);
    unmap_reserved_region(memory,BITNET_MODEL_BYTES);
    fclose(file); close_control();
    FILE *results=fopen(argv[3],"w");
    if (!results) fail("open model load results");
    fprintf(results,"{\"operation\":\"%s\",\"ddr_base\":%" PRIu64 ",\"model_bytes\":%" PRIu64
            ",\"verified_bytes\":%" PRIu64 ",\"write_seconds\":%.9f,\"verify_seconds\":%.9f,\"passed\":true}\n",
            argv[1],BITNET_DDR_BASE,BITNET_MODEL_BYTES,BITNET_MODEL_BYTES,write_seconds,verify_seconds);
    if (fclose(results)) fail("write model load results");
    printf("PASS: %s resident model, %" PRIu64 " bytes; write %.3f s, full readback %.3f s\n",
           argv[1],BITNET_MODEL_BYTES,write_seconds,verify_seconds);
    return EXIT_SUCCESS;
}
