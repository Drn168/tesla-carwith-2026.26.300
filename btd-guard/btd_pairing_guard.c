/*
 * btd_pairing_guard - reversible, fail-closed in-memory guard for Tesla Atom MCU2 btd
 *
 * Root cause (2026.26.300.12, btd md5 78bc57b56a53d7f7cacc4841af573a70):
 *   When the phone submits a Bluetooth pairing PIN while CarWith BLE is advertising,
 *   btd's cm_pairing_ind handler calls QHash<QString,...>::value() at 0x4c74f0 for
 *   the peer BD address. For an address absent from btd's device map, the lookup
 *   returns NULL and btd unconditionally dereferences it at 0x389cc0 (call at
 *   0x38fa75), causing SIGSEGV, bt-reset, and dropping the CarWith BLE link.
 *
 * Fix: replace the 5-byte `call 0x389cc0` at btd+0x38fa75 with
 *   `xor eax, eax; nop; nop; nop` (31 c0 90 90 90).
 *   The following `test rax, rax; je 0x38fd14` then takes the factory
 *   "unknown device id" logging path instead of crashing.
 *
 * Usage:
 *   btd_pairing_guard          # supervise btd, patch on startup / restart
 *   btd_pairing_guard --revert # restore original 5 bytes and exit
 *   btd_pairing_guard --once   # patch current btd once and exit
 */
#ifndef _GNU_SOURCE
#define _GNU_SOURCE
#endif
#include <stdarg.h>
#include <dirent.h>
#include <errno.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ptrace.h>
#include <sys/stat.h>
#include <sys/types.h>
#include <sys/user.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

#define BTD_PATH            "/usr/bin/btd"
#define BTD_EXPECTED_MD5    "78bc57b56a53d7f7cacc4841af573a70"
#define PATCH_OFFSET        0x38fa75u
#define ORIG_BYTES_LEN      5u
static const unsigned char kOrig[ORIG_BYTES_LEN]   = {0xe8, 0x46, 0xa2, 0xff, 0xff};
static const unsigned char kPatched[ORIG_BYTES_LEN]= {0x31, 0xc0, 0x90, 0x90, 0x90};

static void logf(const char *fmt, ...) {
    va_list ap;
    va_start(ap, fmt);
    time_t t = time(NULL);
    struct tm tm;
    localtime_r(&t, &tm);
    char ts[32];
    strftime(ts, sizeof(ts), "%Y-%m-%d %H:%M:%S", &tm);
    fprintf(stderr, "[btd_pairing_guard %s] ", ts);
    vfprintf(stderr, fmt, ap);
    fputc('\n', stderr);
    fflush(stderr);
    va_end(ap);
}

static int verify_btd_md5(void) {
    FILE *fp = popen("md5sum " BTD_PATH, "r");
    if (!fp) { logf("popen(md5sum) failed: %s", strerror(errno)); return -1; }
    char buf[256] = {0};
    if (!fgets(buf, sizeof(buf), fp)) { pclose(fp); logf("md5sum produced no output"); return -1; }
    pclose(fp);
    char md5[64] = {0};
    if (sscanf(buf, "%63s", md5) != 1) { logf("cannot parse md5sum output: %s", buf); return -1; }
    if (strcmp(md5, BTD_EXPECTED_MD5) != 0) {
        logf("FAIL-CLOSED: %s md5=%s != %s", BTD_PATH, md5, BTD_EXPECTED_MD5);
        return -1;
    }
    return 0;
}

static uintptr_t find_btd_base(pid_t pid) {
    char path[64];
    snprintf(path, sizeof(path), "/proc/%d/maps", (int)pid);
    FILE *fp = fopen(path, "r");
    if (!fp) return 0;
    uintptr_t base = 0;
    char line[512];
    while (fgets(line, sizeof(line), fp)) {
        unsigned long long start = 0, end = 0, offset = 0;
        char perms[8] = {0};
        if (sscanf(line, "%llx-%llx %7s %llx", &start, &end, perms, &offset) == 4 &&
            offset == 0 && strstr(line, BTD_PATH)) {
            base = (uintptr_t)start;
            break;
        }
    }
    fclose(fp);
    return base;
}

static pid_t find_btd_pid(void) {
    DIR *d = opendir("/proc");
    if (!d) return -1;
    struct dirent *de;
    pid_t found = -1;
    while ((de = readdir(d)) != NULL) {
        if (de->d_name[0] < '0' || de->d_name[0] > '9') continue;
        pid_t pid = (pid_t)atoi(de->d_name);
        if (pid <= 1) continue;
        char path[64];
        snprintf(path, sizeof(path), "/proc/%d/cmdline", (int)pid);
        FILE *fp = fopen(path, "rb");
        if (!fp) continue;
        char cmd[512] = {0};
        size_t n = fread(cmd, 1, sizeof(cmd) - 1, fp);
        fclose(fp);
        cmd[n] = '\0';
        for (size_t k = 0; k < n; ++k) {
            if (cmd[k] == '\0') cmd[k] = ' ';
        }
        if (strstr(cmd, BTD_PATH) && strstr(cmd, "stack-lgit") && find_btd_base(pid) != 0) {
            found = pid;
            break;
        }
    }
    closedir(d);
    return found;
}

static int read_word(pid_t pid, uintptr_t addr, unsigned long *word) {
    errno = 0;
    long v = ptrace(PTRACE_PEEKDATA, pid, (void *)addr, NULL);
    if (errno != 0) return -1;
    *word = (unsigned long)v;
    return 0;
}

static int patch_btd(pid_t pid, const unsigned char *target, const char *label) {
    uintptr_t base = find_btd_base(pid);
    if (!base) {
        logf("FAIL-CLOSED: cannot resolve %s base in /proc/%d/maps", BTD_PATH, (int)pid);
        return -1;
    }
    uintptr_t addr = base + PATCH_OFFSET;
    uintptr_t aligned = addr & ~(uintptr_t)7u;
    unsigned int lead = (unsigned int)(addr - aligned);
    unsigned int nwords = (lead + ORIG_BYTES_LEN + 7u) / 8u;
    unsigned long words[4] = {0};

    if (ptrace(PTRACE_ATTACH, pid, NULL, NULL) < 0) {
        logf("PTRACE_ATTACH(%d) failed: %s", (int)pid, strerror(errno));
        return -1;
    }
    int status = 0;
    if (waitpid(pid, &status, 0) < 0 || !WIFSTOPPED(status)) {
        logf("waitpid(%d) failed after attach", (int)pid);
        (void)ptrace(PTRACE_DETACH, pid, NULL, NULL);
        return -1;
    }
    for (unsigned int w = 0; w < nwords; ++w) {
        if (read_word(pid, aligned + w * 8u, &words[w]) < 0) {
            logf("PTRACE_PEEKDATA(%d) failed: %s", (int)pid, strerror(errno));
            (void)ptrace(PTRACE_DETACH, pid, NULL, NULL);
            return -1;
        }
    }
    unsigned char cur[ORIG_BYTES_LEN];
    for (size_t i = 0; i < ORIG_BYTES_LEN; ++i) {
        unsigned int bit = (lead + (unsigned int)i) * 8u;
        cur[i] = (unsigned char)((words[bit / 64u] >> (bit % 64u)) & 0xffu);
    }
    if (memcmp(cur, target, ORIG_BYTES_LEN) == 0) {
        logf("already %s at pid=%d base=0x%lx +0x%x", label, (int)pid,
             (unsigned long)base, PATCH_OFFSET);
        (void)ptrace(PTRACE_DETACH, pid, NULL, NULL);
        return 0;
    }
    const unsigned char *expect = (target == kPatched) ? kOrig : kPatched;
    if (memcmp(cur, expect, ORIG_BYTES_LEN) != 0) {
        logf("FAIL-CLOSED: unexpected bytes at pid=%d +0x%x: %02x %02x %02x %02x %02x",
             (int)pid, PATCH_OFFSET, cur[0], cur[1], cur[2], cur[3], cur[4]);
        (void)ptrace(PTRACE_DETACH, pid, NULL, NULL);
        return -1;
    }
    for (size_t i = 0; i < ORIG_BYTES_LEN; ++i) {
        unsigned int bit = (lead + (unsigned int)i) * 8u;
        unsigned int w = bit / 64u, bshift = bit % 64u;
        words[w] &= ~((unsigned long)0xffu << bshift);
        words[w] |= ((unsigned long)target[i]) << bshift;
    }
    for (unsigned int w = 0; w < nwords; ++w) {
        if (ptrace(PTRACE_POKEDATA, pid, (void *)(aligned + w * 8u), (void *)words[w]) < 0) {
            logf("PTRACE_POKEDATA(%d) failed: %s", (int)pid, strerror(errno));
            (void)ptrace(PTRACE_DETACH, pid, NULL, NULL);
            return -1;
        }
    }
    unsigned long check[4] = {0};
    int ok = 1;
    for (unsigned int w = 0; w < nwords; ++w) {
        if (read_word(pid, aligned + w * 8u, &check[w]) < 0 || check[w] != words[w]) ok = 0;
    }
    if (ptrace(PTRACE_DETACH, pid, NULL, NULL) < 0) {
        logf("PTRACE_DETACH(%d) failed: %s", (int)pid, strerror(errno));
        return -1;
    }
    if (!ok) {
        logf("FAIL-CLOSED: verification failed at pid=%d +0x%x", (int)pid, PATCH_OFFSET);
        return -1;
    }
    logf("%s btd pid=%d base=0x%lx (call 0x389cc0 -> xor eax,eax; nop*3)",
         label, (int)pid, (unsigned long)base);
    return 0;
}

int main(int argc, char **argv) {
    int revert = 0, once = 0;
    for (int i = 1; i < argc; ++i) {
        if (strcmp(argv[i], "--revert") == 0) revert = 1;
        else if (strcmp(argv[i], "--once") == 0) once = 1;
        else {
            fprintf(stderr, "Usage: %s [--revert|--once]\n", argv[0]);
            return 2;
        }
    }
    if (getuid() != 0) {
        fprintf(stderr, "Must run as root\n");
        return 1;
    }
    if (verify_btd_md5() != 0) return 1;

    const unsigned char *target = revert ? kOrig : kPatched;
    const char *label = revert ? "REVERTED" : "PATCHED";

    pid_t last = -1;
    for (;;) {
        pid_t pid = find_btd_pid();
        if (pid > 0 && pid != last) {
            (void)patch_btd(pid, target, label);
            last = pid;
        } else if (pid < 0) {
            if (once || revert) logf("btd process not found");
            last = -1;
        }
        if (once || revert) return (last > 0) ? 0 : 1;
        sleep(1);
    }
}
