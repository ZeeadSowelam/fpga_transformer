CC ?= cc
CFLAGS ?= -O2 -std=c11 -Wall -Wextra -Werror

all: control_smoke ddr_bench

control_smoke: control_smoke.c uio_control.c uio_control.h
	$(CC) $(CFLAGS) -o $@ control_smoke.c uio_control.c

ddr_bench: ddr_bench.c uio_control.c uio_control.h board_config.h
	$(CC) $(CFLAGS) -o $@ ddr_bench.c uio_control.c

clean:
	rm -f control_smoke ddr_bench

.PHONY: all clean
