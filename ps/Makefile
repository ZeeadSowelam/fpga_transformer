CC ?= cc
CFLAGS ?= -O2 -std=c11 -Wall -Wextra -Werror

all: control_smoke ddr_bench matvec_bench

control_smoke: control_smoke.c uio_control.c uio_control.h
	$(CC) $(CFLAGS) -o $@ control_smoke.c uio_control.c

ddr_bench: ddr_bench.c uio_control.c uio_control.h board_config.h reserved_memory.c reserved_memory.h
	$(CC) $(CFLAGS) -o $@ ddr_bench.c uio_control.c reserved_memory.c

matvec_bench: matvec_bench.c uio_control.c uio_control.h board_config.h reserved_memory.c reserved_memory.h
	$(CC) $(CFLAGS) -o $@ matvec_bench.c uio_control.c reserved_memory.c

clean:
	rm -f control_smoke ddr_bench matvec_bench

.PHONY: all clean
