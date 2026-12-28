#ifndef DMACOPY_H
#define DMACOPY_H

#include <stdint.h>
#include "xil_io.h"

#define DMACOPY_REG_CTRL           0x00U
#define DMACOPY_REG_STATUS         0x04U
#define DMACOPY_REG_SRC_ADDR       0x08U
#define DMACOPY_REG_DST_ADDR       0x0CU
#define DMACOPY_REG_LENGTH         0x10U
#define DMACOPY_REG_MISMATCH_CNT   0x14U
#define DMACOPY_REG_FIRST_ERR_IDX  0x18U
#define DMACOPY_REG_CYCLE_CNT      0x1CU
#define DMACOPY_REG_IP_ID          0x20U

#define DMACOPY_BRAM0_OFFSET       0x400U
#define DMACOPY_BRAM1_OFFSET       0x800U
#define DMACOPY_BRAM_DEPTH         256U

#define DMACOPY_CTRL_START         (1U << 0)
#define DMACOPY_CTRL_MODE_COPY     (0U << 1)
#define DMACOPY_CTRL_MODE_COMPARE  (1U << 1)
#define DMACOPY_CTRL_MODE_COPY_VER (2U << 1)
#define DMACOPY_CTRL_DIR_0_TO_1    (0U << 3)
#define DMACOPY_CTRL_DIR_1_TO_0    (1U << 3)
#define DMACOPY_CTRL_SOFT_RST      (1U << 4)
#define DMACOPY_CTRL_IRQ_EN        (1U << 5)

#define DMACOPY_STATUS_BUSY        (1U << 0)
#define DMACOPY_STATUS_DONE        (1U << 1)
#define DMACOPY_STATUS_MATCH       (1U << 2)
#define DMACOPY_STATUS_ERR_RANGE   (1U << 3)

typedef struct {
    uint32_t status;
    uint32_t match;
    uint32_t err_range;
    uint32_t mismatch_cnt;
    uint32_t first_err_idx;
    uint32_t cycle_cnt;
} DmaCopy_Result;

uint32_t DmaCopy_GetId(UINTPTR base_addr);
void     DmaCopy_SoftReset(UINTPTR base_addr);

void     DmaCopy_WriteBram0(UINTPTR base_addr, uint32_t word_idx, uint32_t data);
uint32_t DmaCopy_ReadBram0(UINTPTR base_addr, uint32_t word_idx);
void     DmaCopy_WriteBram1(UINTPTR base_addr, uint32_t word_idx, uint32_t data);
uint32_t DmaCopy_ReadBram1(UINTPTR base_addr, uint32_t word_idx);

int      DmaCopy_Run(UINTPTR base_addr,
                     uint32_t mode,
                     uint32_t dir,
                     uint32_t src_word,
                     uint32_t dst_word,
                     uint32_t length_words,
                     DmaCopy_Result *res);

#endif
