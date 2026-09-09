#pragma once
#include <stdint.h>
void verify_reservation(void);
volatile uint32_t *map_reserved_scratch(void);
void unmap_reserved_scratch(volatile uint32_t *mapped);
