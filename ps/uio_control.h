#pragma once
#include <stdint.h>
void fail(const char *message);
void require(int condition, const char *message);
void barrier(void);
uint32_t rd(unsigned offset);
void wr(unsigned offset, uint32_t value);
double now(void);
void open_control(void);
void close_control(void);
void enable_irq(void);
uint32_t wait_irq(void);
uint32_t wait_irq_timeout(int timeout_ms);
