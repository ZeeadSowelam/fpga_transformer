// Reserved-memory validation and aligned Device-memory mappings shared by PS apps.
#define _POSIX_C_SOURCE 200809L
#define _FILE_OFFSET_BITS 64
#include <fcntl.h>
#include <inttypes.h>
#include <stdio.h>
#include <sys/mman.h>
#include <unistd.h>
#include <string.h>
#include "board_config.h"
#include "uio_control.h"
#include "reserved_memory.h"
static uint64_t be64(const unsigned char *p) {
    uint64_t value=0;
    for (unsigned i=0;i<8;i++) value=(value<<8)|p[i];
    return value;
}
void verify_reservation(void) {
    FILE *f=fopen(BITNET_RESERVED_PATH "/reg", "rb");
    if (!f) fail("open live reservation");
    unsigned char reg[17];
    require(fread(reg,1,sizeof reg,f)==16, "Wrong reservation reg size");
    fclose(f);
    require(be64(reg)==BITNET_DDR_BASE && be64(reg+8)==BITNET_DDR_LIMIT-BITNET_DDR_BASE,
            "Live DDR reservation differs from compiled layout");
    require(access(BITNET_RESERVED_PATH "/no-map",F_OK)==0, "Reservation lacks no-map");
    f=fopen("/proc/iomem","r");
    if (!f) fail("open iomem");
    char line[512];
    int visible_ram=0;
    while (fgets(line,sizeof line,f)) {
        uint64_t begin,end;
        if (strstr(line,": System RAM") && sscanf(line," %" SCNx64 "-%" SCNx64,&begin,&end)==2) {
            if (end) visible_ram=1;
            require(end < BITNET_DDR_BASE || begin >= BITNET_DDR_LIMIT, "Reserved DDR overlaps System RAM");
        }
    }
    require(!ferror(f) && visible_ram, "Cannot verify unmasked System RAM ranges; run as root");
    fclose(f);
}

volatile uint32_t *map_reserved_scratch(void) {
    verify_reservation();
    int fd=open("/dev/mem",O_RDWR|O_SYNC|O_CLOEXEC);
    if (fd<0) fail("open reserved DDR");
    void *mapped=mmap(NULL,BITNET_SCRATCH_BYTES,PROT_READ|PROT_WRITE,MAP_SHARED,fd,(off_t)BITNET_SCRATCH_BASE);
    if (mapped==MAP_FAILED) fail("mmap scratch DDR");
    close(fd);
    return mapped;
}
void unmap_reserved_scratch(volatile uint32_t *mapped) {
    if (munmap((void *)mapped,BITNET_SCRATCH_BYTES)) fail("munmap scratch DDR");
}
