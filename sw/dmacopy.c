#include "dmacopy.h"

uint32_t DmaCopy_GetId(UINTPTR base_addr)
{
    return Xil_In32(base_addr + DMACOPY_REG_IP_ID);
}

void DmaCopy_SoftReset(UINTPTR base_addr)
{
    Xil_Out32(base_addr + DMACOPY_REG_CTRL, DMACOPY_CTRL_SOFT_RST);
}

void DmaCopy_WriteBram0(UINTPTR base_addr, uint32_t word_idx, uint32_t data)
{
    Xil_Out32(base_addr + DMACOPY_BRAM0_OFFSET + (word_idx << 2), data);
}

uint32_t DmaCopy_ReadBram0(UINTPTR base_addr, uint32_t word_idx)
{
    return Xil_In32(base_addr + DMACOPY_BRAM0_OFFSET + (word_idx << 2));
}

void DmaCopy_WriteBram1(UINTPTR base_addr, uint32_t word_idx, uint32_t data)
{
    Xil_Out32(base_addr + DMACOPY_BRAM1_OFFSET + (word_idx << 2), data);
}

uint32_t DmaCopy_ReadBram1(UINTPTR base_addr, uint32_t word_idx)
{
    return Xil_In32(base_addr + DMACOPY_BRAM1_OFFSET + (word_idx << 2));
}

int DmaCopy_Run(UINTPTR base_addr,
                uint32_t mode,
                uint32_t dir,
                uint32_t src_word,
                uint32_t dst_word,
                uint32_t length_words,
                DmaCopy_Result *res)
{
    uint32_t st;

    while (Xil_In32(base_addr + DMACOPY_REG_STATUS) & DMACOPY_STATUS_BUSY) {
    }

    Xil_Out32(base_addr + DMACOPY_REG_SRC_ADDR, src_word);
    Xil_Out32(base_addr + DMACOPY_REG_DST_ADDR, dst_word);
    Xil_Out32(base_addr + DMACOPY_REG_LENGTH,   length_words);

    Xil_Out32(base_addr + DMACOPY_REG_CTRL, DMACOPY_CTRL_START | mode | dir);

    do {
        st = Xil_In32(base_addr + DMACOPY_REG_STATUS);
    } while ((st & DMACOPY_STATUS_DONE) == 0U);

    if (res != 0) {
        res->status        = st;
        res->match         = (st & DMACOPY_STATUS_MATCH) ? 1U : 0U;
        res->err_range     = (st & DMACOPY_STATUS_ERR_RANGE) ? 1U : 0U;
        res->mismatch_cnt  = Xil_In32(base_addr + DMACOPY_REG_MISMATCH_CNT);
        res->first_err_idx = Xil_In32(base_addr + DMACOPY_REG_FIRST_ERR_IDX);
        res->cycle_cnt     = Xil_In32(base_addr + DMACOPY_REG_CYCLE_CNT);
    }

    Xil_Out32(base_addr + DMACOPY_REG_STATUS, DMACOPY_STATUS_DONE | DMACOPY_STATUS_ERR_RANGE);

    return (st & DMACOPY_STATUS_ERR_RANGE) ? -1 : 0;
}
