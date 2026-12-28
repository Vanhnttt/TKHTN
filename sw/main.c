#include <stdint.h>
#include "xparameters.h"
#include "xil_printf.h"
#include "xuartlite_l.h"
#include "dmacopy.h"

#ifndef DMACOPY_BASEADDR
#ifdef XPAR_DMACOPY_IP_0_BASEADDR
#define DMACOPY_BASEADDR XPAR_DMACOPY_IP_0_BASEADDR
#else
#define DMACOPY_BASEADDR 0x44A00000U
#endif
#endif

#define UART_BASEADDR STDIN_BASEADDRESS

static char uart_getc(void)
{
    return (char)XUartLite_RecvByte(UART_BASEADDR);
}

static char uart_read_cmd(void)
{
    char c;
    do {
        c = uart_getc();
    } while (c == '\r' || c == '\n' || c == ' ' || c == '\t' || c == '\0');
    return c;
}

static uint32_t uart_read_uint(uint32_t max_val)
{
    uint32_t val = 0U;
    uint32_t digits = 0U;

    while (1) {
        char c = uart_getc();
        if (c == '\r' || c == '\n') {
            if (digits > 0U) {
                xil_printf("\r\n");
                break;
            }
        } else if ((c == '\b' || c == 0x7F) && digits > 0U) {
            val /= 10U;
            digits--;
            xil_printf("\b \b");
        } else if (c >= '0' && c <= '9' && digits < 5U) {
            uint32_t next = val * 10U + (uint32_t)(c - '0');
            if (next <= max_val) {
                val = next;
                digits++;
                XUartLite_SendByte(UART_BASEADDR, (u8)c);
            }
        }
    }
    return val;
}

static void print_hw_timing(uint32_t cycles, uint32_t words)
{
    uint32_t us_int  = cycles / 100U;
    uint32_t us_frac = cycles % 100U;
    uint32_t bytes   = words * 4U;
    uint32_t mbps    = (cycles > 0U) ? ((bytes * 100U) / cycles) : 0U;

    xil_printf("    Cycles = %u | Time = %u.%02u us (@100MHz) | Throughput = ~%u MB/s\r\n",
               cycles, us_int, us_frac, mbps);
}

static void load_default_pattern(void)
{
    uint32_t i;
    for (i = 0U; i < DMACOPY_BRAM_DEPTH; i++) {
        DmaCopy_WriteBram0(DMACOPY_BASEADDR, i, 0xA5000000U + i);
        DmaCopy_WriteBram1(DMACOPY_BASEADDR, i, 0x00000000U);
    }
}

static void inspect_brams(uint32_t start_idx, uint32_t count)
{
    uint32_t i;
    if (start_idx >= DMACOPY_BRAM_DEPTH) {
        start_idx = 0U;
    }
    if (start_idx + count > DMACOPY_BRAM_DEPTH) {
        count = DMACOPY_BRAM_DEPTH - start_idx;
    }

    xil_printf("\r\n  Idx |   BRAM0    |   BRAM1    | Status\r\n");
    xil_printf("  ----+------------+------------+--------\r\n");
    for (i = 0U; i < count; i++) {
        uint32_t idx = start_idx + i;
        uint32_t v0  = DmaCopy_ReadBram0(DMACOPY_BASEADDR, idx);
        uint32_t v1  = DmaCopy_ReadBram1(DMACOPY_BASEADDR, idx);
        xil_printf("  %3u | 0x%08X | 0x%08X | %s\r\n",
                   idx, v0, v1, (v0 == v1) ? "OK" : "DIFF <---");
    }
}

static void run_auto_test(void)
{
    DmaCopy_Result res;
    uint32_t ip_id;
    int status;
    int pass = 1;

    xil_printf("\r\n================ FULL AUTO-TEST SUITE ================\r\n");

    ip_id = DmaCopy_GetId(DMACOPY_BASEADDR);
    xil_printf("[1] IP_ID = 0x%08X (Exp 0xDC010100) -> %s\r\n",
               ip_id, (ip_id == 0xDC010100U) ? "PASS" : "FAIL");
    if (ip_id != 0xDC010100U) pass = 0;

    xil_printf("[2] Loading 256 words into BRAM0 & clearing BRAM1...\r\n");
    load_default_pattern();

    status = DmaCopy_Run(DMACOPY_BASEADDR, DMACOPY_CTRL_MODE_COPY,
                         DMACOPY_CTRL_DIR_0_TO_1, 0U, 0U, 256U, &res);
    xil_printf("[3] COPY 256 words: rc=%d, cycles=%u -> %s\r\n",
               status, res.cycle_cnt, (status == 0 && res.cycle_cnt == 257U) ? "PASS" : "FAIL");
    if (status != 0 || res.cycle_cnt != 257U) pass = 0;

    status = DmaCopy_Run(DMACOPY_BASEADDR, DMACOPY_CTRL_MODE_COMPARE,
                         DMACOPY_CTRL_DIR_0_TO_1, 0U, 0U, 256U, &res);
    xil_printf("[4] COMPARE (exact): match=%u, mismatch=%u, cycles=%u -> %s\r\n",
               res.match, res.mismatch_cnt, res.cycle_cnt,
               (res.match == 1U && res.mismatch_cnt == 0U) ? "PASS" : "FAIL");
    if (res.match != 1U || res.mismatch_cnt != 0U) pass = 0;

    DmaCopy_WriteBram1(DMACOPY_BASEADDR, 25U,  0xDEADBEEFU);
    DmaCopy_WriteBram1(DMACOPY_BASEADDR, 100U, 0xBAD0CAFEU);
    status = DmaCopy_Run(DMACOPY_BASEADDR, DMACOPY_CTRL_MODE_COMPARE,
                         DMACOPY_CTRL_DIR_0_TO_1, 0U, 0U, 256U, &res);
    xil_printf("[5] COMPARE (2 errs): match=%u, mismatch=%u, first=%u -> %s\r\n",
               res.match, res.mismatch_cnt, res.first_err_idx,
               (res.match == 0U && res.mismatch_cnt == 2U && res.first_err_idx == 25U) ? "PASS" : "FAIL");
    if (res.match != 0U || res.mismatch_cnt != 2U || res.first_err_idx != 25U) pass = 0;

    status = DmaCopy_Run(DMACOPY_BASEADDR, DMACOPY_CTRL_MODE_COPY_VER,
                         DMACOPY_CTRL_DIR_0_TO_1, 0U, 0U, 256U, &res);
    xil_printf("[6] COPY+VERIFY 256: match=%u, mismatch=%u, cycles=%u -> %s\r\n",
               res.match, res.mismatch_cnt, res.cycle_cnt,
               (res.match == 1U && res.cycle_cnt == 514U) ? "PASS" : "FAIL");
    if (res.match != 1U || res.cycle_cnt != 514U) pass = 0;

    status = DmaCopy_Run(DMACOPY_BASEADDR, DMACOPY_CTRL_MODE_COPY,
                         DMACOPY_CTRL_DIR_0_TO_1, 250U, 0U, 20U, &res);
    xil_printf("[7] OOB Range Test : rc=%d, err_range=%u -> %s\r\n",
               status, res.err_range, (status == -1 && res.err_range == 1U) ? "PASS" : "FAIL");
    if (status != -1 || res.err_range != 1U) pass = 0;

    xil_printf("======================================================\r\n");
    xil_printf("  OVERALL RESULT: %s\r\n", pass ? "ALL 7/7 TESTS PASSED!" : "FAILED!");
    xil_printf("======================================================\r\n");
}

static void run_speed_race(void)
{
    const uint32_t TOTAL_BLOCKS = 15000U;
    const uint32_t STEP_BLOCKS  = 1500U;
    DmaCopy_Result res;
    uint32_t iter, i;

    xil_printf("\r\n======== SPEED RACE: HW dmacopy_ip vs SW CPU =========\r\n");
    xil_printf("Task: Copy %u blocks x 1 KB (~15 MB total) BRAM0 -> BRAM1\r\n", TOTAL_BLOCKS);

    xil_printf("\r\n[HW] dmacopy_ip running : ");
    for (iter = 0U; iter < TOTAL_BLOCKS; iter++) {
        DmaCopy_Run(DMACOPY_BASEADDR, DMACOPY_CTRL_MODE_COPY,
                    DMACOPY_CTRL_DIR_0_TO_1, 0U, 0U, 256U, &res);
        if ((iter + 1U) % STEP_BLOCKS == 0U) {
            xil_printf("#");
        }
    }
    xil_printf(" DONE!\r\n");
    print_hw_timing(res.cycle_cnt, 256U);

    xil_printf("\r\n[SW] MicroBlaze loop    : ");
    for (iter = 0U; iter < TOTAL_BLOCKS; iter++) {
        for (i = 0U; i < DMACOPY_BRAM_DEPTH; i++) {
            uint32_t val = DmaCopy_ReadBram0(DMACOPY_BASEADDR, i);
            DmaCopy_WriteBram1(DMACOPY_BASEADDR, i, val);
        }
        if ((iter + 1U) % STEP_BLOCKS == 0U) {
            xil_printf("#");
        }
    }
    xil_printf(" DONE!\r\n");

    DmaCopy_Run(DMACOPY_BASEADDR, DMACOPY_CTRL_MODE_COMPARE,
                DMACOPY_CTRL_DIR_0_TO_1, 0U, 0U, 256U, &res);
    xil_printf("\r\n[Verify] Post-race HW COMPARE: match=%u, mismatch=%u\r\n",
               res.match, res.mismatch_cnt);
    xil_printf("======================================================\r\n");
}

static void print_menu(void)
{
    uint32_t ip_id = DmaCopy_GetId(DMACOPY_BASEADDR);
    xil_printf("\r\n======================================================\r\n");
    xil_printf("  Arty A7-35T MicroBlaze - dmacopy_ip Interactive Demo\r\n");
    xil_printf("  Base: 0x%08X | IP_ID: 0x%08X | 2x1KB BRAM\r\n",
               (unsigned int)DMACOPY_BASEADDR, ip_id);
    xil_printf("======================================================\r\n");
    xil_printf("  [1] Run Full Auto-Test Suite (7/7 Tests)\r\n");
    xil_printf("  [2] Load Test Pattern (BRAM0=0xA5000000+i, BRAM1=0)\r\n");
    xil_printf("  [3] Inspect BRAM0 vs BRAM1 Table (16 words)\r\n");
    xil_printf("  [4] Hardware COPY         (BRAM0 -> BRAM1, 256w)\r\n");
    xil_printf("  [5] Hardware COPY Reverse (BRAM1 -> BRAM0, 256w)\r\n");
    xil_printf("  [6] Hardware COMPARE      (BRAM0 vs BRAM1, 256w)\r\n");
    xil_printf("  [7] Inject Error into BRAM1 at custom index (0..255)\r\n");
    xil_printf("  [8] Hardware COPY+VERIFY  (Repair & Verify 256w)\r\n");
    xil_printf("  [9] Test Range Error (ERR_RANGE) & Soft Reset\r\n");
    xil_printf("  [0] Speed Race: Hardware DMA vs Software CPU Loop\r\n");
    xil_printf("  [m] Show Menu\r\n");
    xil_printf("======================================================\r\n");
}

int main(void)
{
    DmaCopy_Result res;
    uint32_t idx;
    int status;

    load_default_pattern();
    print_menu();

    while (1) {
        xil_printf("\r\nSelect [0-9, m]: ");
        char cmd = uart_read_cmd();
        xil_printf("%c\r\n", cmd);

        switch (cmd) {
            case '1':
                run_auto_test();
                break;

            case '2':
                load_default_pattern();
                xil_printf("[OK] Loaded BRAM0 = 0xA5000000+i, cleared BRAM1 = 0.\r\n");
                inspect_brams(0U, 8U);
                break;

            case '3':
                xil_printf("Enter start index (0..255) + Enter: ");
                idx = uart_read_uint(255U);
                inspect_brams(idx, 16U);
                break;

            case '4':
                status = DmaCopy_Run(DMACOPY_BASEADDR, DMACOPY_CTRL_MODE_COPY,
                                     DMACOPY_CTRL_DIR_0_TO_1, 0U, 0U, 256U, &res);
                xil_printf("[COPY 0->1] rc=%d, status=0x%02X\r\n", status, res.status);
                print_hw_timing(res.cycle_cnt, 256U);
                break;

            case '5':
                status = DmaCopy_Run(DMACOPY_BASEADDR, DMACOPY_CTRL_MODE_COPY,
                                     DMACOPY_CTRL_DIR_1_TO_0, 0U, 0U, 256U, &res);
                xil_printf("[COPY 1->0] rc=%d, status=0x%02X\r\n", status, res.status);
                print_hw_timing(res.cycle_cnt, 256U);
                break;

            case '6':
                status = DmaCopy_Run(DMACOPY_BASEADDR, DMACOPY_CTRL_MODE_COMPARE,
                                     DMACOPY_CTRL_DIR_0_TO_1, 0U, 0U, 256U, &res);
                xil_printf("[COMPARE] rc=%d | MATCH=%u | MISMATCH_CNT=%u",
                           status, res.match, res.mismatch_cnt);
                if (res.mismatch_cnt > 0U) {
                    xil_printf(" | FIRST_ERR_IDX=%u", res.first_err_idx);
                }
                xil_printf("\r\n");
                print_hw_timing(res.cycle_cnt, 256U);
                break;

            case '7':
                xil_printf("Enter BRAM1 index to corrupt (0..255) + Enter: ");
                idx = uart_read_uint(255U);
                DmaCopy_WriteBram1(DMACOPY_BASEADDR, idx, 0xDEADBEEFU);
                xil_printf("[INJECT] Wrote 0xDEADBEEF to BRAM1[%u].\r\n", idx);
                inspect_brams((idx >= 2U) ? (idx - 2U) : 0U, 5U);
                break;

            case '8':
                status = DmaCopy_Run(DMACOPY_BASEADDR, DMACOPY_CTRL_MODE_COPY_VER,
                                     DMACOPY_CTRL_DIR_0_TO_1, 0U, 0U, 256U, &res);
                xil_printf("[COPY+VERIFY] rc=%d | MATCH=%u | MISMATCH_CNT=%u\r\n",
                           status, res.match, res.mismatch_cnt);
                print_hw_timing(res.cycle_cnt, 256U);
                break;

            case '9':
                status = DmaCopy_Run(DMACOPY_BASEADDR, DMACOPY_CTRL_MODE_COPY,
                                     DMACOPY_CTRL_DIR_0_TO_1, 250U, 0U, 20U, &res);
                xil_printf("[OOB TEST] src=250, len=20 (>256) -> rc=%d, ERR_RANGE=%u\r\n",
                           status, res.err_range);
                DmaCopy_SoftReset(DMACOPY_BASEADDR);
                xil_printf("[SOFT_RST] STATUS after reset = 0x%02X\r\n",
                           Xil_In32(DMACOPY_BASEADDR + DMACOPY_REG_STATUS));
                break;

            case '0':
                run_speed_race();
                break;

            case 'm':
            case 'M':
                print_menu();
                break;

            case '\r':
            case '\n':
                break;

            default:
                xil_printf("Unknown key. Press 'm' for menu.\r\n");
                break;
        }
    }

    return 0;
}
